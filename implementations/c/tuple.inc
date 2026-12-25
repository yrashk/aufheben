#include "float.inc"

/* Compile nested products once. Keep projections separate from the
   primitive tape used by the engine for proposal selection. */
typedef struct {
    ah_product plan;
    program leaf[64];
    float_field floats[64];
    projection maps[64];
    bool first, replay, invalid;
    json *low, *high;
} tuple_context;

static bool compile_part(tuple_context *t, json *obj, unsigned depth) {
    ah_product *p = &t->plan;
    if (depth > 32 || p->count >= AH_MAX_SPANS || !json_object_is_type(obj, json_type_object))
        return false;
    json *kind = json_object_object_get(obj,"kind");
    if (!json_object_is_type(kind,json_type_string)) return false;
    const char *name = json_object_get_string(kind);
    int fields = json_object_object_length(obj);
    ah_span *span = &p->spans[p->count++];
    span->first = p->leaves;
    bool tuple = !strcmp(name,"tuple");
    if (depth == 1 && (t->replay || !tuple) && json_object_object_get_ex(obj,"fail_at",&t->low)) {
        if (!t->low || (tuple && !json_object_is_type(t->low,json_type_array))) return false;
        fields--;
        if (json_object_object_get_ex(obj,"fail_through",&t->high)) {
            if (!t->high || (tuple && !json_object_is_type(t->high,json_type_array))) return false;
            fields--;
        }
    }
    if (tuple) {
        json *parts = json_object_object_get(obj,"parts");
        if (fields != 2 || !json_object_is_type(parts,json_type_array) ||
            (!t->replay && !json_object_array_length(parts))) return false;
        span->kind = 'T';
        for (size_t i=0; i<json_object_array_length(parts); i++)
            if (!compile_part(t,json_object_array_get_idx(parts,i),depth+1)) return false;
    } else {
        if (p->leaves == 64) return false;
        program *v = &t->leaf[p->leaves];
        bool mapped = !strcmp(name,"affine");
        if (mapped || !strcmp(name,"integer")) {
            v->integer = true;
            if (fields != (mapped ? 5 : 3) ||
                !number(json_object_object_get(obj,"lo"),&v->lo) ||
                !number(json_object_object_get(obj,"hi"),&v->hi) || v->lo > v->hi)
                return false;
            if (mapped) {
                projection *map = &t->maps[p->leaves];
                map->scale = decimal(json_object_object_get(obj,"scale"));
                map->offset = decimal(json_object_object_get(obj,"offset"));
                if (p->count == AH_MAX_SPANS || !valid_decimal(map->scale,COEFF_DIGITS) ||
                    !valid_decimal(map->offset,COEFF_DIGITS))
                    return false;
                span->kind = 'A';
                p->count++;
                p->spans[p->count-1] = (ah_span){p->leaves,1,p->count,'I'};
            } else span->kind = 'I';
        } else if (!strcmp(name,"float")) {
            if (!compile_float(&t->floats[p->leaves],obj,fields)) return false;
            span->kind = 'F';
            p->float_width[p->leaves] = t->floats[p->leaves].width;
        } else {
            span->kind = 'B';
            if (!strcmp(name,"boolean") && fields == 1) v->p = .5;
            else if (!strcmp(name,"weighted") && fields == 2) {
                json *prob = json_object_object_get(obj,"p");
                if (!json_object_is_type(prob,json_type_double) &&
                    !json_object_is_type(prob,json_type_int)) return false;
                v->p = json_object_get_double(prob);
                if (!(v->p >= 0 && v->p <= 1)) return false;
            } else return false;
            p->probability[p->leaves] = v->p;
        }
        p->leaves++;
    }
    span->end = p->count;
    span->width = p->leaves - span->first;
    return true;
}

/* Tuple ordering compares displayed values, including nested prefix
   lengths. Do not compare the flattened raw tape or encoded JSON text. */
enum { UNORDERED = 2 };
static int compare_bound(tuple_context *t, unsigned index, json *bound) {
    const ah_span *s = &t->plan.spans[index];
    if (s->kind == 'A') {
        const char *limit = json_object_is_type(bound,json_type_boolean)
            ? (json_object_get_boolean(bound) ? "1" : "0") : decimal(bound);
        if (!valid_decimal(limit,IMAGE_DIGITS)) {
            t->invalid = true;
            return 0;
        }
        return decimal_order(t->maps[s->first].image,limit);
    }
    if (s->kind != 'T') {
        wide limit, value = t->leaf[s->first].value;
        double x = t->floats[s->first].value;
        if (s->kind=='F' && isnan(x)) return UNORDERED;
        if (json_object_is_type(bound,json_type_double)) {
            double y = json_object_get_double(bound);
            if (isnan(y)) return UNORDERED;
            if (s->kind=='F') return (x>y) - (x<y);
            return -real_order(y,value);
        }
        if (json_object_is_type(bound,json_type_boolean)) limit = json_object_get_boolean(bound);
        else if (!number(bound,&limit)) {
            t->invalid = true;
            return 0;
        }
        if (s->kind=='F') return real_order(x,limit);
        return (value > limit) - (value < limit);
    }
    if (!json_object_is_type(bound,json_type_array)) {
        t->invalid = true;
        return 0;
    }
    size_t length = json_object_array_length(bound), j = 0;
    for (unsigned i=index+1; i<s->end; i=t->plan.spans[i].end) {
        if (j == length) return 1;
        int order = compare_bound(t,i,json_object_array_get_idx(bound,j++));
        if (order || t->invalid) return order;
    }
    return j < length ? -1 : 0;
}

static bool tuple_draw(ah_case *tc, void *ctx) {
    tuple_context *t = ctx;
    for (unsigned i=0; i<t->plan.leaves; i++) {
        program *v = &t->leaf[i];
        if (t->floats[i].width) {
            if (!ah_draw_float(tc,&t->floats[i])) {
                t->invalid = true;
                return false;
            }
        } else if (v->integer) {
            v->raw = sample(tc,v->lo,v->hi);
            if (t->maps[i].scale) project(&t->maps[i],v->raw);
            else v->value = v->raw;
        } else v->value = ah_bool(tc,v->p);
    }
    if (!t->low) return !t->replay;
    int order = compare_bound(t,0,t->low);
    return order == UNORDERED || order < 0 || (t->high && compare_bound(t,0,t->high) > 0);
}

static void tuple_values(const tuple_context *t, unsigned index) {
    const ah_span *s = &t->plan.spans[index];
    if (s->kind == 'T') {
        putchar('[');
        for (unsigned i=index+1; i<s->end; i=t->plan.spans[i].end) {
            if (i != index+1) putchar(',');
            tuple_values(t,i);
        }
        putchar(']');
    } else if (s->kind == 'B') printf("%s", flag(t->leaf[s->first].value));
    else if (s->kind == 'F') printf("[\"f64\",\"%016" PRIx64 "\"]",t->floats[s->first].projected);
    else if (s->kind == 'A') print_image(t->maps[s->first].image);
    else integer(t->leaf[s->first].value);
}

static void tuple_observe(void *ctx, const char *phase, enum ah_status status, bool accepted) {
    tuple_context *t = ctx;
    if (!t->first) putchar(',');
    t->first = false;
    printf("{\"phase\":\"%s\",\"verdict\":\"%s\",\"draws\":[", phase,
           status == AH_FAIL ? "fail" : "pass");
    tuple_values(t,0);
    if (!strcmp(phase,"unreported")) {
        printf("],\"choice_nodes\":null}");
        return;
    }
    if (!strcmp(phase,"shrink")) printf("],\"accepted\":%s,\"choice_nodes\":[",flag(accepted));
    else printf("],\"choice_nodes\":[");
    for (unsigned i=0; i<t->plan.leaves; i++) {
        const program *v = &t->leaf[i];
        if (i) putchar(',');
        if (t->floats[i].width) float_node(&t->floats[i]);
        else if (v->integer) integer_node(v,v->raw);
        else boolean_node(v);
    }
    printf("]}");
}

static bool tuple_request(json *input, json *obj, bool replay) {
    wide seed, budget;
    tuple_context t = {.first=true, .replay=replay};
    if (replay) {
        json *blob = json_object_object_get(input,"blob");
        if (!json_object_is_type(blob,json_type_string) || !compile_part(&t,obj,1)) return false;
        ah_result result = ah_replay(tuple_draw,&t,json_object_get_string(blob));
        if (result.status == AH_INVALID || t.invalid) return false;
        printf("{\"blob\":\"%s\",\"event\":",result.blob);
        tuple_observe(&t,"final",result.status,false);
        puts("}");
        return true;
    }
    if (!number(json_object_object_get(input,"seed"),&seed) || seed < 0 || seed > UINT64_MAX ||
        !number(json_object_object_get(input,"budget"),&budget) || budget < 1 || budget > 100000 ||
        !compile_part(&t,obj,1)) return false;
    if (t.low) {
        /* Float generation with predicates is currently scalar and bounded. */
        float_field *f = &t.floats[0];
        if (!f->width || fabs(f->lo)>=0x1p53 || fabs(f->hi)>=0x1p53) return false;
        compare_bound(&t,0,t.low);
        if (t.high) compare_bound(&t,0,t.high);
        if (t.invalid) return false;
    }
    printf("{\"trace\":[");
    ah_result result = ah_check_product(&t.plan, tuple_draw, &t, seed, budget, tuple_observe);
    if (result.status==AH_FAIL) {
        printf("],\"result\":{\"status\":\"fail\",\"draws\":[");
        tuple_values(&t,0);
        printf("],\"blob\":\"%s\"}}\n",result.blob);
        return true;
    }
    printf("],\"result\":{\"status\":\"%s\"}}\n",result.status == AH_PASS ? "pass" : "invalid");
    return true;
}
