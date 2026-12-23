// Direct 0.43.1 control for the original Lean generator, bypassing its
// signed integer codec. Input is seed, budget and two WIDTH-byte hex strings.
#include "hegel.h"
#include <inttypes.h>
#include <stdio.h>

#ifndef WIDTH
#define WIDTH 17
#endif

#define CALL(expr) do { if ((expr) != HEGEL_OK) return 2; } while (0)

int main(void) {
    uint64_t seed, budget;
    uint8_t lo[WIDTH], hi[WIDTH], value[WIDTH];
    while (scanf("%" SCNu64 "%" SCNu64, &seed, &budget) == 2) {
        for (int i = 0; i < WIDTH; ++i) if (scanf("%2hhx", &lo[i]) != 1) return 1;
        for (int i = 0; i < WIDTH; ++i) if (scanf("%2hhx", &hi[i]) != 1) return 1;
        hegel_context_t *ctx = hegel_context_new();
        hegel_settings_t *s = NULL;
        hegel_run_t *run = NULL;
        CALL(hegel_settings_new(ctx, &s));
        CALL(hegel_settings_set_database(ctx, s, ""));
        CALL(hegel_settings_set_test_cases(ctx, s, budget));
        CALL(hegel_settings_set_seed(ctx, s, seed, 1));
        CALL(hegel_settings_set_phases(ctx, s, HEGEL_PHASE_GENERATE | HEGEL_PHASE_SHRINK));
        CALL(hegel_settings_set_report_multiple_failures(ctx, s, 0));
        CALL(hegel_settings_set_verbosity(ctx, s, HEGEL_VERBOSITY_QUIET));
        CALL(hegel_run_start(ctx, s, NULL, NULL, &run));
        for (;;) {
            hegel_test_case_t *tc = NULL;
            CALL(hegel_next_test_case(ctx, run, &tc));
            if (!tc) break;
            size_t len = 0;
            CALL(hegel_generate_integer_big(ctx, tc, lo, WIDTH, hi, WIDTH, value, WIDTH, &len));
            if (!len || len > WIDTH) return 3;
            for (size_t i = 0; i < len; ++i) printf("%02x", value[i]);
            putchar(' ');
            CALL(hegel_mark_complete(ctx, tc, HEGEL_STATUS_VALID, NULL));
            CALL(hegel_test_case_free(ctx, tc));
        }
        putchar('\n');
        CALL(hegel_run_free(ctx, run));
        CALL(hegel_settings_free(ctx, s));
        hegel_context_free(ctx);
    }
    return 0;
}
