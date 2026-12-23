#include "hegel.h"
#include <inttypes.h>
#include <stdio.h>

static bool pack(ah_case *tc, void *ctx) {
    (void)ctx;
    int items = ah_int(tc, 1, 1000);
    // Only full crates count toward the requested number of cases.
    if (items % 1000 != 0) return ah_reject(tc);
    return (items / 1000) * 1000 == items;
}

int main(void) {
    // Suppress the early warning so the runner can reach its rejection limit.
    ah_result result = ah_check_filtered(pack, NULL, 7, 11, true);
    uint64_t valid = result.cases - result.rejected;
    printf("accepted %" PRIu64 ", rejected %" PRIu64 "\n", valid, result.rejected);
    if (result.status != AH_PASS) return 1;
    return valid == 11 ? 0 : 2;
}
