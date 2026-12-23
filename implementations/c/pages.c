#include "hegel.h"
#include <stdio.h>

static int pages(int rows) {
    return (rows + 9) / 10;
}

static bool fits(ah_case *tc, void *ctx) {
    // Draw inside the callback so replay supplies the original row count.
    int rows = ah_int(tc, 0, 200);
    *(int *)ctx = rows;
    return 10 * pages(rows) >= rows;
}

int main(int argc, char **argv) {
    int rows = 0;
    ah_result result = argc == 2
        ? ah_replay(fits, &rows, argv[1])
        : ah_check(fits, &rows, 42, 100);
    if (result.status == AH_FAIL)
        printf("rows=%d pages=%d %s\n", rows, pages(rows), result.blob);
    if (result.status == AH_INVALID) puts("invalid recording or draw");
    return result.status;
}
