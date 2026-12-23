#include "hegel.h"
#include <stdio.h>

static bool mirror(ah_case *tc, void *ctx) {
    (void)ctx;
    // Borrow the case only for this invocation of the callback.
    int i = ah_int(tc, 0, 7);
    int j = 7 - i;
    return 0 <= j && j < 8;
}

int main(void) {
    ah_result result = ah_check(mirror, NULL, 42, 100);
    if (result.status == AH_FAIL) puts(result.blob);
    return result.status;
}
