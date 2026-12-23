#define _POSIX_C_SOURCE 200809L
#include "hegel.h"
#include <json-c/json.h>
#include <errno.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef json_object json;
typedef struct {
    int64_t lo, hi, divisor, scale, offset;
    double p;
    bool integer, first, even;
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

static bool number(json *x, int64_t *out) {
    const char *s = decimal(x);
    char *end;
    errno = 0;
    *out = strtoll(s, &end, 10);
    return *s && !*end && !errno;
}

static void integer(int64_t x) {
    if (x == INT64_MIN) printf("[\"integer\",\"%" PRId64 "\"]", x);
    else printf("%" PRId64, x);
}

static const char *flag(bool x) { return x ? "true" : "false"; }

static bool observe(ah_case *tc, void *ctx) {
    program *p = ctx;
    if (!p->first) putchar(',');
    p->first = false;
    int64_t raw = p->integer ? ah_int(tc, p->lo, p->hi) : 0;
    // Map the callback value only. Replay and choice metadata use the source.
    int64_t x = (int64_t)((__int128)raw * p->scale + p->offset);
    bool reject = (p->even && x % 2) || (p->divisor && x % p->divisor);
    printf("{\"phase\":\"generate\",\"verdict\":\"%s\",\"draws\":[", reject ? "reject" : "pass");
    if (p->integer) {
        integer(x);
        printf("],\"choice_nodes\":[{\"type\":\"integer\",\"value\":");
        integer(raw);
        printf(",\"was_forced\":false,\"constraints\":{\"weights\":null,\"shrink_towards\":0,\"min_value\":");
        integer(p->lo);
        printf(",\"max_value\":");
        integer(p->hi);
    } else {
        const char *v = flag(ah_bool(tc, p->p));
        printf("%s],\"choice_nodes\":[{\"type\":\"boolean\",\"value\":%s,"
               "\"was_forced\":%s,\"constraints\":{\"p\":%.17g", v, v, flag(p->p==1 || p->p==0), p->p);
        if (p->p == 0 || p->p == 1) printf(".0");
    }
    printf("}}]}");
    return reject ? ah_reject(tc) : true;
}

static bool request(json *input) {
    json *obj = json_object_object_get(input, "program");
    json *kind = json_object_object_get(obj, "kind");
    if (!json_object_is_type(kind, json_type_string) ||
        json_object_object_length(input) != 3) return false;
    const char *name = json_object_get_string(kind);
    const char *seed = decimal(json_object_object_get(input, "seed"));
    char *end;
    errno = 0;
    uint64_t s = strtoull(seed, &end, 10);
    if (!*seed || *seed == '-' || *end || errno) return false;
    int64_t n;
    if (!number(json_object_object_get(input, "budget"), &n) || n < 1 || n > 100000) return false;
    program p = {.first=true, .p=.5, .scale=1};
    int fields = json_object_object_length(obj);
    bool suppress = false;
    bool affine = !strcmp(name, "affine");
    if (!strcmp(name, "integer") || affine) {
        if (affine) {
            if (!number(json_object_object_get(obj, "scale"), &p.scale) ||
                !number(json_object_object_get(obj, "offset"), &p.offset)) return false;
            fields -= 2;
        }
        json *v;
        if (json_object_object_get_ex(obj, "multiple_of", &v)) {
            if (!number(v, &p.divisor) || p.divisor <= 0) return false;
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
        if (fields != 3) return false;
        if (!number(json_object_object_get(obj, "lo"), &p.lo) ||
            !number(json_object_object_get(obj, "hi"), &p.hi) || p.lo > p.hi) return false;
        // Both extrema of an affine map occur at endpoints, even for negative scales.
        __int128 left = (__int128)p.lo * p.scale + p.offset;
        __int128 right = (__int128)p.hi * p.scale + p.offset;
        if (left < INT64_MIN || left > INT64_MAX || right < INT64_MIN || right > INT64_MAX)
            return false;
        p.integer = true;
    } else if (!strcmp(name, "weighted") && fields == 2) {
        json *prob = json_object_object_get(obj, "p");
        if (!prob) return false;
        p.p = json_object_get_double(prob);
        if (!(p.p >= 0 && p.p <= 1)) return false;
    } else if (strcmp(name,"boolean") || fields != 1) return false;
    printf("{\"trace\":[");
    ah_result r = ah_check_filtered(observe, &p, s, n, suppress);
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
        if (!request(input)) puts("{\"error\":\"unsupported\"}");
        json_object_put(input);
        fflush(stdout);
    }
    free(line);
    return 0;
}
