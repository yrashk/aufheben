#include "hegel.h"
#include <stdio.h>

static bool wrap(ah_case *tc, void *ctx) {
    int length = ah_int(tc, 1, 20);
    // The upper bound is inclusive. Recompute it whenever length changes.
    int i = ah_int(tc, 0, length - 1);
    int next = (i + 1) % length;
    int *pair = ctx;
    pair[0] = length;
    pair[1] = i;
    return 0 <= next && next < length;
}

int main(void) {
    int pair[2];
    ah_result result = ah_check(wrap, pair, 3, 100);
    if (result.status == AH_FAIL)
        printf("length %d, index %d\n", pair[0], pair[1]);
    return result.status;
}
