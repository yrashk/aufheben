// Linux x86-64 device boundary. Lira passes uint64_t words using the SysV ABI.
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// Stable json-c ABI, allowing a build with the runtime package alone.
typedef struct json_object Json;
extern Json *json_tokener_parse(const char *);
extern Json *json_object_object_get(const Json *, const char *);
extern Json *json_object_array_get_idx(const Json *, size_t);
extern int json_object_get_type(const Json *);
extern double json_object_get_double(const Json *);
extern uint64_t json_object_get_uint64(const Json *);
extern const char *json_object_get_string(Json *);
extern int json_object_put(Json *);
#define get json_object_object_get

typedef uint64_t U;
static U bits(double p) {
    U n;
    memcpy(&n, &p, sizeof n);
    return p == 0 ? 0 : n;
}
static double unit(U x) { return (x >> 11) * 0x1p-53; }
static double x, d, v;
static U transform(U a, U b, U i) {
    static const double shape[] = {.08,.8,.12,2.2,
        .25,.25,.25,.25,.25,.25,.25,.25,.25,.125,.125,.125,.125,.125,.25,.25,4};
    d = shape[i] + (shape[i] < 1) - 1.0/3;
    x = sqrt(-2*log(1-unit(a))) * cos(2*M_PI*unit(b));
    double t = 1 + x/sqrt(9*d);
    v = t*t*t;
    return t > 0;
}
static U compare_density(U unused, U b) {
    (void)unused;
    double u = unit(b);
    return u < 1-0.0331*x*x*x*x || log(u) < 0.5*x*x+d*(1-v+log(v));
}
struct devices { U (*transform)(U,U,U); U (*density)(U,U); U (*event)(U,U); };
extern U check(struct devices *, U *, U, U);

#ifdef SELF_TEST
#include <assert.h>
int main(void) {
    struct devices table = {transform, compare_density, NULL};
    U state[9] = {[8]=bits(.5)}, child[4];
    assert(check(&table,state,42,2) == 1 && state[0] == 2);
    assert(check(&table,state,42,9) == 0 && state[0] == 3);
    assert(check(&table,state,1462930,3) == 0 && state[0] == 3);
    state[8] = bits(0.706340004723616);
    assert(check(&table,state,1543962,1) == 1);
    state[8] = bits(0.7063400047236161);
    assert(check(&table,state,1543962,1) == 0);
    state[8] = bits(0.);
    assert(check(&table,state,42,1) == 1);
    memcpy(child, state+4, sizeof child);
    state[8] = bits(1.);
    assert(check(&table,state,42,1) == 0);
    assert(memcmp(child, state+4, sizeof child) == 0);
    state[8] = bits(0x1p-1074);
    assert(check(&table,state,42,1) == 1);
    assert(memcmp(child, state+4, sizeof child) != 0);
    memcpy(child, state+4, sizeof child);
    state[8] = bits(.5);
    check(&table,state,42,1);
    assert(memcmp(child, state+4, sizeof child) == 0);
}
#else
static int first;
static double probability;
static U emit_event(U n, U forced) {
    const char *s = n ? "true" : "false";
    printf("%s{\"draws\":[%s],\"phase\":\"generate\",\"verdict\":\"pass\","
           "\"choice_nodes\":[{\"type\":\"boolean\",\"constraints\":{\"p\":%.17e},"
           "\"value\":%s,\"was_forced\":%s}]}", first ? "" : ",", s, probability, s,
           forced ? "true" : "false");
    first = 0;
    return 1;
}
int main(void) {
    struct devices table = {transform, compare_density, emit_event};
    char *line = NULL;
    size_t size = 0;
    while (getline(&line, &size, stdin) > 0) {
        Json *r = json_tokener_parse(line), *p = get(r,"program"), *seed = get(r,"seed");
        const char *kind = json_object_get_string(get(p,"kind"));
        U budget = json_object_get_uint64(get(r,"budget"));
        if (seed && json_object_get_type(seed)==5)
            seed = json_object_array_get_idx(seed,1);
        int weighted = kind && !strcmp(kind,"weighted");
        Json *q = get(p,"p");
        probability = weighted ? json_object_get_double(q) : .5;
        if (!kind || (!weighted && strcmp(kind,"boolean")) ||
            (weighted && (!q || (json_object_get_type(q)!=2 && json_object_get_type(q)!=3))) ||
            !(0 <= probability && probability <= 1) || get(r,"op") || !seed ||
            !budget || budget>100000 || get(p,"fail_at")) {
            puts("{\"error\":\"unsupported program\"}");
        } else {
            U state[9];
            state[8] = bits(probability);
            first = 1;
            fputs("{\"trace\":[",stdout);
            check(&table,state,json_object_get_uint64(seed),budget);
            puts("],\"result\":{\"status\":\"pass\"}}");
        }
        json_object_put(r);
        fflush(stdout);
    }
    free(line);
}
#endif
