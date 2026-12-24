/* Compile nested products once. Keep projections separate from the
   primitive tape used by the engine for proposal selection. */
typedef struct {
    ah_product plan;
    program leaf[64];
    bool first;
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
    if (!strcmp(name,"tuple")) {
        json *parts = json_object_object_get(obj,"parts");
        if (fields != 2 || !json_object_is_type(parts,json_type_array) ||
            !json_object_array_length(parts)) return false;
        span->kind = 'T';
        for (size_t i=0; i<json_object_array_length(parts); i++)
            if (!compile_part(t,json_object_array_get_idx(parts,i),depth+1)) return false;
    } else {
        if (p->leaves == 64) return false;
        program *v = &t->leaf[p->leaves];
        bool mapped = !strcmp(name,"affine");
        if (mapped || !strcmp(name,"integer")) {
            v->integer = true;
            v->scale = 1;
            if (fields != (mapped ? 5 : 3) ||
                !number(json_object_object_get(obj,"lo"),&v->lo) ||
                !number(json_object_object_get(obj,"hi"),&v->hi) || v->lo > v->hi)
                return false;
            if (mapped) {
                if (p->count == AH_MAX_SPANS ||
                    !number(json_object_object_get(obj,"scale"),&v->scale) ||
                    !number(json_object_object_get(obj,"offset"),&v->offset) || !fits_map(v))
                    return false;
                span->kind = 'A';
                p->count++;
                p->spans[p->count-1] = (ah_span){p->leaves,1,p->count,'I'};
            } else span->kind = 'I';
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

static bool tuple_draw(ah_case *tc, void *ctx) {
    tuple_context *t = ctx;
    for (unsigned i=0; i<t->plan.leaves; i++) {
        program *v = &t->leaf[i];
        if (v->integer) {
            v->raw = sample(tc,v->lo,v->hi);
            v->value = v->raw*v->scale + v->offset;
        } else v->value = ah_bool(tc,v->p);
    }
    return true;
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
    else integer(t->leaf[s->first].value);
}

static void tuple_observe(void *ctx, const char *phase, enum ah_status status, bool accepted) {
    (void)status;
    (void)accepted;
    tuple_context *t = ctx;
    if (!t->first) putchar(',');
    t->first = false;
    printf("{\"phase\":\"%s\",\"verdict\":\"pass\",\"draws\":[", phase);
    tuple_values(t,0);
    printf("],\"choice_nodes\":[");
    for (unsigned i=0; i<t->plan.leaves; i++) {
        const program *v = &t->leaf[i];
        if (i) putchar(',');
        if (v->integer) integer_node(v,v->raw);
        else boolean_node(v);
    }
    printf("]}");
}

static bool tuple_request(json *input, json *obj) {
    wide seed, budget;
    tuple_context t = {.first=true};
    if (!number(json_object_object_get(input,"seed"),&seed) || seed < 0 || seed > UINT64_MAX ||
        !number(json_object_object_get(input,"budget"),&budget) || budget < 1 || budget > 100000 ||
        !compile_part(&t,obj,1)) return false;
    printf("{\"trace\":[");
    ah_result result = ah_check_product(&t.plan, tuple_draw, &t, seed, budget, tuple_observe);
    printf("],\"result\":{\"status\":\"%s\"}}\n",result.status == AH_PASS ? "pass" : "invalid");
    return true;
}
