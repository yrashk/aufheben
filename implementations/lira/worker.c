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
extern size_t json_object_array_length(const Json *);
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
// The JSON device keeps the tuple shape and serializes the flat tape
// produced by Lira. Only Lira advances the stream or decides a draw.
enum { MAX_LEAVES = 64, MAX_NODES = 34 * MAX_LEAVES };
// Preorder tree. A Boolean contains one primitive. Tuple tags encode arity.
struct node { U tag, start, width; struct node *end; U used; };
static struct node nodes[MAX_NODES], *cursor;
struct group { U count; struct node *members[MAX_LEAVES]; };
static struct group groups[MAX_NODES];
static U history[100000];
struct plan {
    U streams[8], weights[MAX_LEAVES], length;
    struct group *groups;
    struct node *nodes, *end;
    U *history;
    U group_count, emitted, source, attempts, candidate, proposal;
};
_Static_assert(sizeof(struct plan)==664 && sizeof(struct node)==40 &&
               sizeof(struct group)==520, "worker.fi layout");
static Json *program;
static size_t count, position;
static double weights[MAX_LEAVES];
static U values[MAX_LEAVES], flags[MAX_LEAVES];
static int first;

static int compile(Json *p, int depth) {
    if (!p || depth > 32 || get(p,"fail_at")) return 0;
    const char *kind = json_object_get_string(get(p,"kind"));
    if (!kind || cursor == nodes+MAX_NODES) return 0;
    struct node *slot = cursor++;
    *slot = (struct node){.start=count};
    if (!strcmp(kind,"tuple")) {
        Json *parts = get(p,"parts");
        if (!parts || json_object_get_type(parts)!=5 || !json_object_array_length(parts)) return 0;
        slot->tag = 1 + json_object_array_length(parts);
        for (size_t i=0; i<json_object_array_length(parts); i++)
            if (!compile(json_object_array_get_idx(parts,i), depth+1)) return 0;
        slot->width = count-slot->start;
        slot->end = cursor;
        return 1;
    }
    if (count == MAX_LEAVES) return 0;
    double probability = .5;
    if (!strcmp(kind,"weighted")) {
        Json *q = get(p,"p");
        if (!q || (json_object_get_type(q)!=2 && json_object_get_type(q)!=3)) return 0;
        probability = json_object_get_double(q);
        if (!(0 <= probability && probability <= 1)) return 0;
    } else if (strcmp(kind,"boolean")) return 0;
    if (cursor == nodes+MAX_NODES) return 0;
    *slot = (struct node){1,count,1,cursor+1,0};
    *cursor = (struct node){0,count,1,cursor+1,0};
    cursor++;
    weights[count++] = probability;
    return 1;
}

static void print_draw(Json *p) {
    if (strcmp(json_object_get_string(get(p,"kind")),"tuple")) {
        fputs(values[position++] ? "true" : "false",stdout);
        return;
    }
    Json *parts = get(p,"parts");
    putchar('[');
    for (size_t i=0; i<json_object_array_length(parts); i++) {
        if (i) putchar(',');
        print_draw(json_object_array_get_idx(parts,i));
    }
    putchar(']');
}

static U emit_event(U n, U forced) {
    values[position] = n;
    flags[position++] = forced;
    if (position < count) return 1;
    printf("%s{\"draws\":[", first ? "" : ",");
    position = 0;
    print_draw(program);
    position = 0;
    fputs("],\"phase\":\"generate\",\"verdict\":\"pass\",\"choice_nodes\":[",stdout);
    for (size_t i=0; i<count; i++)
        printf("%s{\"type\":\"boolean\",\"constraints\":{\"p\":%.17e},"
               "\"value\":%s,\"was_forced\":%s}", i ? "," : "", weights[i],
               values[i] ? "true" : "false", flags[i] ? "true" : "false");
    fputs("]}",stdout);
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
        program = p;
        count = position = 0;
        cursor = nodes;
        if (!kind || get(r,"op") || !seed || !budget || budget>100000 ||
            !compile(p,0)) {
            puts("{\"error\":\"unsupported program\"}");
        } else {
            struct plan state = {.length=count, .nodes=nodes, .end=cursor,
                                 .groups=groups, .history=history};
            for (size_t i=0; i<count; i++) state.weights[i] = bits(weights[i]);
            first = 1;
            fputs("{\"trace\":[",stdout);
            check(&table,state.streams,json_object_get_uint64(seed),budget);
            puts("],\"result\":{\"status\":\"pass\"}}");
        }
        json_object_put(r);
        fflush(stdout);
    }
    free(line);
}
#endif
