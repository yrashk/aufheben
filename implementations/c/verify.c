/* Standalone comparison of public draws and final scalar and list recordings. */
#include "hegel.h"
#ifdef NDEBUG
#error "The verifier requires assertions"
#endif
#include <assert.h>
#include <json-c/json.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef json_object json;
#define field json_object_object_get
#define at json_object_array_get_idx
#define length json_object_array_length
#define string json_object_get_string

static const char *decimal(json *x) {
    if (json_object_is_type(x, json_type_array)) {
        assert(length(x) == 2 && !strcmp(string(at(x, 0)), "integer"));
        return string(at(x, 1));
    }
    assert(json_object_is_type(x, json_type_int));
    return string(x);
}
static int64_t integer(json *x) {
    return strtoll(decimal(x), NULL, 10);
}

typedef struct {
    json *trace;
    size_t seen;
    int64_t lo, hi, threshold, observed;
    bool boolean, filtered, list, dependent;
    unsigned minimum, maximum;
    json *expected;
} comparison;

static void compare_list(ah_case *tc, comparison *c, json *expected) {
    int64_t values[64];
    unsigned n = ah_int_list(tc,c->minimum,c->maximum,c->lo,c->hi,values);
    assert(n == length(expected));
    c->observed = 0;
    for (unsigned i=0; i<n; i++) {
        assert(values[i] == integer(at(expected,i)));
        c->observed += values[i];
    }
}

static bool generate(ah_case *tc, void *data) {
    comparison *c = data;
    assert(c->seen < length(c->trace));
    json *event = at(c->trace, c->seen++);
    json *draws = field(event, "draws");
    assert(!strcmp(string(field(event, "verdict")), "pass"));
    if (c->dependent) {
        assert(length(draws) == 3);
        int64_t a = ah_int(tc,c->lo,c->hi);
        int64_t b = ah_int(tc,c->lo,c->hi);
        assert(a == integer(at(draws,0)) && b == integer(at(draws,1)));
        assert(ah_int(tc,a < b ? a : b,a < b ? b : a) == integer(at(draws,2)));
        return true;
    }
    assert(length(draws) == 1);
    if (c->list) compare_list(tc,c,at(draws,0));
    else if (c->boolean) {
        assert(json_object_is_type(at(draws, 0), json_type_boolean));
        assert(ah_bool(tc, .5) == json_object_get_boolean(at(draws, 0)));
    } else {
        assert(ah_int(tc, c->lo, c->hi) == integer(at(draws, 0)));
    }
    return true;
}

static bool below(ah_case *tc, void *data) {
    comparison *c = data;
    if (c->list) compare_list(tc,c,c->expected);
    else c->observed = ah_int(tc, c->lo, c->hi);
    return (c->filtered && c->observed % 2) || c->observed < c->threshold;
}

int main(int argc, char **argv) {
    unsigned generated = 0, replayed = 0, skipped = 0;
    assert(argc > 1);
    for (int i = 1; i < argc; i++) {
        json *root = json_object_from_file(argv[i]);
        assert(root);
        json *runs = field(root, "runs");
        int budget = json_object_get_int(field(field(root, "settings"), "test_cases"));
        for (size_t j = 0; j < length(runs); j++) {
            json *run = at(runs, j), *p = field(run, "program"), *result = field(run, "result");
            const char *kind = string(field(p, "kind"));
            comparison c = {.trace=field(run, "trace"), .boolean=!strcmp(kind, "boolean")};
            c.dependent = !strcmp(kind,"dependent");
            c.list = !strcmp(kind, "list");
            if (c.list) {
                c.minimum = integer(field(p,"minimum"));
                c.maximum = integer(field(p,"maximum"));
            } else if (!c.boolean && !c.dependent && strcmp(kind, "integer")) {
                skipped++;
                continue;
            }
            if (!c.boolean) {
                c.lo = integer(field(p, "lo"));
                c.hi = integer(field(p, "hi"));
            }
            if (field(p, "fail_at")) {
                c.filtered = json_object_get_boolean(field(p, "even_only"));
                c.threshold = integer(field(p, "fail_at"));
                const char *blob = string(field(result, "blob"));
                c.expected = at(field(result,"draws"),0);
                ah_result failure = ah_replay(below, &c, blob);
                assert(failure.status == AH_FAIL && !strcmp(blob, failure.blob));
                if (!c.list) assert(c.observed == integer(c.expected));
                assert(c.observed < INT64_MAX);
                c.threshold = c.observed + 1;
                assert(ah_replay(below, &c, blob).status == AH_PASS);
                replayed++;
                if (c.list) continue;
                c.lo = c.threshold;
                assert(ah_replay(below, &c, blob).status == AH_INVALID);
            } else {
                uint64_t seed = strtoull(decimal(field(run, "seed")), NULL, 10);
                assert(ah_check(generate, &c, seed, budget).status == AH_PASS);
                assert(c.seen == length(c.trace));
                generated++;
            }
        }
        json_object_put(root);
    }
    printf("%u generation runs, %u final replays, %u skipped\n", generated, replayed, skipped);
    return !(generated && replayed);
}
