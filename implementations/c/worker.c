#define _POSIX_C_SOURCE 200809L
#include "internal.h"
#include <json-c/json.h>
#include <errno.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "projection.inc"

typedef json_object json;

typedef struct {
    wide lo, hi, divisor, floor, ceiling, raw, value;
    scalar_projection *map;
    const char *lower, *upper;
    double p;
    bool integer, first, even, list, dependent, bounded, threshold, zero_sum_only;
    wide values[64];
    unsigned minimum, maximum, size;
} program;

static const char *decimal(json *x) {
    if (json_object_is_type(x, json_type_int)) return json_object_get_string(x);
    if (json_object_is_type(x, json_type_array) && json_object_array_length(x) == 2) {
        json *tag = json_object_array_get_idx(x, 0);
        json *v = json_object_array_get_idx(x, 1);
        if (json_object_is_type(tag, json_type_string) &&
            !strcmp(json_object_get_string(tag), "integer") && json_object_is_type(v, json_type_string))
            return json_object_get_string(v);
    }
    return "";
}

static bool number(json *x, wide *out) {
    const char *s = decimal(x);
    bool negative = *s == '-';
    if (negative) s++;
    if (!*s) return false;
    uwide value = 0, limit = ((uwide)1 << (AH_BITS-1)) - !negative;
    for (; *s; s++) {
        unsigned digit = *s - '0';
        if (digit > 9 || value > (limit-digit)/10) return false;
        value = 10*value + digit;
    }
    *out = (wide)(negative ? -value : value);
    return true;
}

static void integer(wide x) {
    if (x > INT64_MIN && x <= INT64_MAX) {
        printf("%" PRId64, (int64_t)x);
        return;
    }
    char buffer[RAW_SPACE], *s = buffer + sizeof buffer;
    *--s = 0;
    uwide magnitude = x < 0 ? -(uwide)x : (uwide)x;
    do {
        *--s = '0' + magnitude%10;
        magnitude /= 10;
    } while (magnitude);
    if (x < 0) *--s = '-';
    printf("[\"integer\",\"%s\"]", s);
}

static const char *flag(bool x) { return x ? "true" : "false"; }

static bool rejected(const program *p) {
    return (p->even && p->value % 2) || (p->divisor && p->value % p->divisor);
}

static wide sample(ah_case *tc, wide lo, wide hi) {
    if (lo < INT64_MIN || hi > UINT64_MAX || (hi > INT64_MAX && lo < 0))
#if AH_BITS == 1088
        return ah_int1088(tc,lo,hi);
#elif AH_BITS > 128
        return ah_int192(tc,lo,hi);
#else
        return ah_int128(tc,lo,hi);
#endif
    if (hi > INT64_MAX) return ah_uint(tc,lo,hi);
    return ah_int(tc,lo,hi);
}

static bool evaluate(ah_case *tc, void *ctx) {
    program *p = ctx;
    if (p->dependent) {
        wide a = p->values[0] = sample(tc,p->lo,p->hi);
        wide b = p->values[1] = sample(tc,p->lo,p->hi);
        p->value = sample(tc,a < b ? a : b,a < b ? b : a);
    } else if (p->list) {
        if (p->hi > INT64_MAX) {
            uint64_t xs[64];
            p->size = ah_uint_list(tc,p->minimum,p->maximum,p->lo,p->hi,xs);
            for (unsigned i=0; i<p->size; i++) p->values[i] = xs[i];
        } else {
            int64_t xs[64];
            p->size = ah_int_list(tc,p->minimum,p->maximum,p->lo,p->hi,xs);
            for (unsigned i=0; i<p->size; i++) p->values[i] = xs[i];
        }
        __int128 sum = 0;
        for (unsigned i=0; i<p->size; i++) sum += p->values[i];
        if ((p->zero_sum_only && sum != 0) ||
            (p->even && sum % 2) || (p->divisor && sum % p->divisor)) return ah_reject(tc);
        return !p->threshold || sum < p->floor || (p->bounded && sum > p->ceiling);
    } else {
        p->raw = p->integer ? sample(tc, p->lo, p->hi) : ah_bool(tc, p->p);
        if (p->map) {
            scalar_projection *map = p->map;
            project_into(map->scale, map->offset, p->raw, map->cols, map->width, map->image);
            const char *y = p->map->image;
            if ((p->even && (y[strlen(y)-1]-'0') % 2) ||
                (map->large_divisor && !large_multiple(y,map->large_divisor,(char *)map->cols)) ||
                (p->divisor && !divisible(y, p->divisor))) return ah_reject(tc);
            return !p->threshold || decimal_order(y, p->lower) < 0 ||
                   (p->bounded && decimal_order(y, p->upper) > 0);
        }
        p->value = p->raw;
    }
    if (rejected(p)) return ah_reject(tc);
    return !p->threshold || p->value < p->floor || (p->bounded && p->value > p->ceiling);
}

static void integer_node(const program *p, wide value) {
    printf("{\"type\":\"integer\",\"value\":");
    integer(value);
    printf(",\"was_forced\":false,\"constraints\":{\"weights\":null,\"shrink_towards\":0,\"min_value\":");
    integer(p->lo);
    printf(",\"max_value\":");
    integer(p->hi);
    printf("}}");
}

static void list_values(const program *p) {
    putchar('[');
    for (unsigned i=0; i<p->size; i++) {
        if (i) putchar(',');
        integer(p->values[i]);
    }
    putchar(']');
}

static void emit_list(const program *p) {
    list_values(p);
    printf("],\"choice_nodes\":[");
    for (unsigned i=0; i<=p->size; i++) {
        if (p->minimum != p->maximum) {
            if (i) putchar(',');
            printf("{\"type\":\"boolean\",\"value\":%s,\"was_forced\":%s,\"constraints\":{\"p\":%.17g}}",
                   flag(i<p->size), flag(i<p->minimum || i==p->maximum),
                   ah_continue_probability(p->minimum, p->maximum));
        }
        if (i == p->size) break;
        if (i || p->minimum != p->maximum) putchar(',');
        integer_node(p, p->values[i]);
    }
}

static void boolean_node(const program *p) {
    printf("{\"type\":\"boolean\",\"value\":%s,"
           "\"was_forced\":%s,\"constraints\":{\"p\":%.17g", flag(p->value), flag(p->p==1 || p->p==0), p->p);
    if (p->p == 0 || p->p == 1) printf(".0");
    printf("}}");
}

static void scalar_image(const program *p) {
    if (p->map) print_image(p->map->image);
    else integer(p->value);
}

static void emit(const program *p, const char *phase, const char *verdict, bool accepted) {
    printf("{\"phase\":\"%s\",\"verdict\":\"%s\",\"draws\":[", phase, verdict);
    if (!strcmp(phase, "unreported")) {
        if (p->list) list_values(p); else scalar_image(p);
        printf("],\"choice_nodes\":null}");
        return;
    }
    if (p->list) {
        if (!strcmp(verdict, "interrupted")) {
            printf("],\"choice_nodes\":[");
            integer_node(p,p->values[0]);
        } else emit_list(p);
    } else if (p->dependent) {
        wide a = p->values[0], b = p->values[1];
        integer(a); putchar(','); integer(b); putchar(','); integer(p->value);
        printf("],\"choice_nodes\":[");
        integer_node(p,a); putchar(','); integer_node(p,b); putchar(',');
        program bounds = {.lo=a < b ? a : b, .hi=a < b ? b : a};
        integer_node(&bounds,p->value);
    } else if (p->integer) {
        scalar_image(p);
        printf("],\"choice_nodes\":[");
        integer_node(p, p->raw);
    } else {
        const char *v = flag(p->value);
        printf("%s],\"choice_nodes\":[", v);
        boolean_node(p);
    }
    putchar(']');
    if (!strcmp(phase, "shrink")) printf(",\"accepted\":%s", flag(accepted));
    putchar('}');
}

static void observe(void *ctx, const char *phase, enum ah_status status, bool accepted) {
    program *p = ctx;
    if (!p->first) putchar(',');
    p->first = false;
    emit(p, phase, status == AH_REJECT ? "reject" : status == AH_FAIL ? "fail" :
         status == AH_PASS ? "pass" : "interrupted", accepted);
}

/* A bounded window with no multiple of the filter divisor cannot
   reach shrinking. Compare rounded quotients to avoid wide overflow. */
static bool filtered_window(const program *p) {
    if (!p->bounded || !p->divisor || p->floor > p->ceiling) return false;
    wide first = p->floor / p->divisor + (p->floor % p->divisor > 0);
    wide last = p->ceiling / p->divisor - (p->ceiling % p->divisor < 0);
    return first > last;
}

#include "tuple.inc"

#include "dependent.inc"

static bool request(json *input, scalar_projection *map) {
    json *obj = json_object_object_get(input, "program");
    json *kind = json_object_object_get(obj, "kind");
    json *option;
    bool observe_rejection = false;
    bool specified = json_object_object_get_ex(input, "observe_rejection", &option);
    if (specified) {
        if (!json_object_is_type(option, json_type_boolean) || !json_object_object_get(input,"op"))
            return false;
        observe_rejection = json_object_get_boolean(option);
    }
    if (!json_object_is_type(kind, json_type_string) ||
        json_object_object_length(input) != 3 + specified) return false;
    const char *name = json_object_get_string(kind);
    json *op = json_object_object_get(input, "op");
    if (op && (!json_object_is_type(op, json_type_string) ||
               strcmp(json_object_get_string(op), "replay"))) return false;
    if (!strcmp(name,"tuple") || (op && !strcmp(name,"float"))) return !specified && tuple_request(input, obj, op != NULL);
    program p = {.first=true, .p=.5, .ceiling=-1};
    int fields = json_object_object_length(obj);
    bool suppress = false;
    bool affine = !strcmp(name, "affine");
    p.list = !strcmp(name, "list");
    p.dependent = !strcmp(name, "dependent");
    if (!strcmp(name, "integer") || affine || p.list || p.dependent) {
        if (p.dependent && !op && json_object_object_get(obj, "fail_at")) return false;
        if (p.list) {
            wide min, max;
            if (!number(json_object_object_get(obj, "minimum"), &min) ||
                !number(json_object_object_get(obj, "maximum"), &max) ||
                min < 0 || min > max || max > 64) return false;
            p.minimum = min;
            p.maximum = max;
            fields -= 2;
        }
        if (affine) {
            if (!prepare_projection(map, decimal(json_object_object_get(obj, "scale")),
                                    decimal(json_object_object_get(obj, "offset")))) return false;
            p.map = map;
            fields -= 2;
        }
        json *v;
        if (json_object_object_get_ex(obj, "multiple_of", &v)) {
            if (number(v, &p.divisor)) {
                if (p.divisor <= 0) return false;
            } else {
                const char *d = decimal(v);
                if ((p.dependent && !op) || !valid_decimal(d, SIZE_MAX) || *d == '-') return false;
                if (p.list) {
                    /* 64 uint64 elements sum to less than 2^70. A positive
                       divisor outside signed wide can only divide zero. */
                    p.zero_sum_only = true;
                } else {
                    if (!affine && !p.dependent && !prepare_projection(map, "1", "0")) return false;
                    map->large_divisor = d;
                    p.map = map;
                }
            }
            fields--;
        }
        if (json_object_object_get_ex(obj, "even_only", &v)) {
            if (!json_object_is_type(v, json_type_boolean)) return false;
            p.even = json_object_get_boolean(v);
            fields--;
        }
        if (json_object_object_get_ex(obj, "suppress_filter", &v)) {
            if (!json_object_is_type(v, json_type_boolean)) return false;
            suppress = json_object_get_boolean(v);
            fields--;
        }
        if (op || json_object_object_get(obj, "fail_at")) {
            v = json_object_object_get(obj, "fail_at");
            json *upper;
            p.bounded = json_object_object_get_ex(obj, "fail_through", &upper);
            fields -= 1 + p.bounded;
            if (op && p.dependent)
                return fields == 3 && dependent_replay(input,obj,&p,observe_rejection);
            p.threshold = true;
            p.ceiling = UINT64_MAX;
            /* A changed predicate may lie one past the largest raw
               choice. Compare it in the identity projection's image. */
            if (!p.map && (!number(v, &p.floor) || (p.bounded && !number(upper, &p.ceiling)))) {
                if (p.list || p.dependent || !prepare_projection(map, "1", "0")) return false;
                p.map = map;
            }
            if (p.map) {
                p.lower = decimal(v);
                if (!valid_decimal(p.lower, SIZE_MAX)) return false;
                if (p.bounded) {
                    p.upper = decimal(upper);
                    if (!valid_decimal(p.upper, SIZE_MAX)) return false;
                }
            }
        }
        if (fields != 3) return false;
        if (!number(json_object_object_get(obj, "lo"), &p.lo) ||
            !number(json_object_object_get(obj, "hi"), &p.hi) || p.lo > p.hi) return false;
        if (p.list && (p.lo < INT64_MIN || p.hi > UINT64_MAX ||
                       (p.hi > INT64_MAX && p.lo < 0))) return false;
        if (p.list && !op && p.threshold && !filtered_window(&p) &&
            (p.minimum != 1 || p.maximum != 1) &&
            (p.minimum != 2 || p.maximum != 2 || p.lo > 0 || p.hi < 0)) return false;
        if (!op && p.threshold && !ah_rankable(p.lo, p.hi)) return false;
        p.integer = true;
    } else if (!strcmp(name, "weighted") && fields == 2) {
        json *prob = json_object_object_get(obj, "p");
        if (!prob) return false;
        p.p = json_object_get_double(prob);
        if (!(p.p >= 0 && p.p <= 1)) return false;
    } else if (strcmp(name,"boolean") || fields != 1) return false;
    if (op) {
        json *blob = json_object_object_get(input, "blob");
        if (!p.integer || !json_object_is_type(blob, json_type_string)) return false;
        ah_result replay = ah_replay(evaluate, &p, json_object_get_string(blob));
        if (replay.status == AH_INVALID || (replay.status == AH_REJECT && !observe_rejection)) {
            puts("{\"error\":\"did not reproduce\"}");
            return true;
        }
        printf("{\"blob\":\"%s\",\"event\":", replay.blob);
        emit(&p, "final", replay.status == AH_REJECT ? "reject" :
             replay.status == AH_FAIL ? "fail" : "pass", false);
        puts("}");
        return true;
    }
    const char *seed = decimal(json_object_object_get(input, "seed"));
    char *end;
    errno = 0;
    uint64_t s = strtoull(seed, &end, 10);
    if (!*seed || *seed == '-' || *end || errno) return false;
    wide n;
    if (!number(json_object_object_get(input, "budget"), &n) || n < 1 || n > 100000) return false;
    printf("{\"trace\":[");
    ah_result r = ah_check_traced(evaluate, &p, s, n, suppress, observe);
    if (r.status == AH_FAIL) {
        printf("],\"result\":{\"status\":\"fail\",\"draws\":[");
        if (p.list) list_values(&p); else scalar_image(&p);
        printf("],\"blob\":\"%s\"}}\n", r.blob);
        return true;
    }
    if (r.status == AH_FILTER_TOO_MUCH) {
        puts("],\"result\":{\"status\":\"health_check\",\"check\":\"filter_too_much\"}}");
        return true;
    }
    printf("],\"result\":{\"status\":\"%s\"}}\n", r.status == AH_PASS ? "pass" :
           r.status == AH_UNSATISFIABLE ? "unsatisfiable" : "invalid");
    return true;
}

int main(void) {
    char *line = NULL;
    size_t cap = 0;
    while (getline(&line, &cap, stdin) >= 0) {
        json *input = json_tokener_parse(line);
        scalar_projection map = {0};
        if (!request(input, &map)) puts("{\"error\":\"unsupported\"}");
        free(map.cols);
        free(map.image);
        json_object_put(input);
        fflush(stdout);
    }
    free(line);
    return 0;
}
