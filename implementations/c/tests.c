#include "hegel.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

static bool monotone(ah_case *tc, void *ctx) {
    int64_t v = ah_int(tc, -100, 100);
    int64_t *pair = ctx;
    pair[0] = v;
    return v < pair[1];
}

static bool mixed(ah_case *tc, void *ctx) {
    bool a = ah_bool(tc, 1);
    bool b = ah_bool(tc, 0);
    int64_t x = ah_int(tc, INT64_MIN, INT64_MIN);
    int64_t y = ah_int(tc, INT64_MAX, INT64_MAX);
    *(bool *)ctx = a && !b && x == INT64_MIN && y == INT64_MAX;
    return false;
}

static bool packet(ah_case *tc, void *ctx) {
    int count = ah_int(tc, 0, 10);
    int *input = ctx;
    input[0] = count;
    for (int i = 1; i <= count; i++) input[i] = ah_int(tc, 0, 10);
    return count == 0;
}

static bool boundary(ah_case *tc, void *ctx) {
    (void)ctx;
    int64_t x = ah_int(tc, INT64_MIN, INT64_MAX);
    int64_t y = ah_int(tc, x, INT64_MAX);
    return y >= x;
}

static bool too_many(ah_case *tc, void *ctx) {
    (void)ctx;
    for (int i = 0; i < 65; i++) ah_bool(tc, .5);
    return true;
}

static bool bad_range(ah_case *tc, void *ctx) {
    (void)ctx;
    ah_int(tc, 1, -1);
    return true;
}

int main(void) {
    int64_t pair[] = {0, 17};
    ah_result r = ah_check(monotone, pair, 123, 100);
    assert(r.status == AH_FAIL && pair[0] == 17);
    assert(ah_replay(monotone, pair, r.blob).status == AH_FAIL);
    pair[1]++;
    assert(ah_replay(monotone, pair, r.blob).status == AH_PASS);
    assert(ah_replay(monotone, pair, "AAEAAAAACgEAAAAB").status == AH_PASS && pair[0] == 1);
    assert(ah_replay(monotone, pair, "AAEAAAAACgEAAAA=").status == AH_INVALID);
    assert(ah_replay(monotone, pair, "!!!!").status == AH_INVALID);
    bool valid = false;
    r = ah_check(mixed, &valid, 99, 10);
    assert(r.status == AH_FAIL && valid);
    valid = false;
    assert(ah_replay(mixed, &valid, r.blob).status == AH_FAIL && valid);
    assert(ah_replay(monotone, pair, r.blob).status == AH_INVALID);
    int input[11] = {0};
    r = ah_check(packet, input, 275, 1);
    assert(r.status == AH_FAIL && input[0] == 1 && !input[1]);
    assert(!strcmp(r.blob, "AAIAAAAACgEAAAABAAoBAAAAAA=="));
    assert(ah_replay(packet, input, "AXicY2IAAi5GIMEIpQABDgAb").status == AH_FAIL);
    assert(input[0] == 1 && input[1] == 1);
    assert(ah_check(boundary, NULL, UINT64_MAX, 200).status == AH_PASS);
    assert(ah_check(bad_range, NULL, 0, 1).status == AH_INVALID);
    assert(ah_check(too_many, NULL, 0, 1).status == AH_INVALID);
    assert(ah_check(boundary, NULL, 0, 0).status == AH_INVALID);
    puts("C callback checks passed");
}
