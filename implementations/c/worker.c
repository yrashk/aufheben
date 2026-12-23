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
    int64_t lo, hi;
    double p;
    bool integer, first;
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
    printf("{\"phase\":\"generate\",\"verdict\":\"pass\",\"draws\":[");
    if (p->integer) {
        int64_t x = ah_int(tc, p->lo, p->hi);
        integer(x);
        printf("],\"choice_nodes\":[{\"type\":\"integer\",\"value\":");
        integer(x);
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
    return true;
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
    program p = {.first=true, .p=.5};
    int fields = json_object_object_length(obj);
    if (!strcmp(name, "integer") && fields == 3) {
        if (!number(json_object_object_get(obj, "lo"), &p.lo) ||
            !number(json_object_object_get(obj, "hi"), &p.hi) || p.lo > p.hi) return false;
        p.integer = true;
    } else if (!strcmp(name, "weighted") && fields == 2) {
        json *prob = json_object_object_get(obj, "p");
        if (!prob) return false;
        p.p = json_object_get_double(prob);
        if (!(p.p >= 0 && p.p <= 1)) return false;
    } else if (strcmp(name,"boolean") || fields != 1) return false;
    printf("{\"trace\":[");
    ah_result r = ah_check(observe, &p, s, n);
    printf("],\"result\":{\"status\":\"%s\"}}\n", r.status == AH_PASS ? "pass" : "invalid");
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
