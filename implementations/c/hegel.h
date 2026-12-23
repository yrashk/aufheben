#ifndef AUFHEBEN_C_HEGEL_H
#define AUFHEBEN_C_HEGEL_H

#include <stdbool.h>
#include <stdint.h>

typedef struct ah_case ah_case;
/* The callback borrows the case for one invocation. The caller owns ctx. */
typedef bool (*ah_property)(ah_case *tc, void *ctx);

enum ah_status { AH_PASS, AH_FAIL, AH_INVALID, AH_FILTER_TOO_MUCH, AH_UNSATISFIABLE, AH_REJECT };
typedef struct {
    enum ah_status status;
    uint64_t cases; /* generation attempts, including rejections */
    uint64_t rejected;
    char blob[2741]; /* V1 failure or consumed prefix of a completed replay */
} ah_result;

/* Bounds are inclusive. Bad arguments or more than 64 ordinary choices invalidate
   the case. Draws then return the lower endpoint or false. */
int64_t ah_int(ah_case *tc, int64_t lo, int64_t hi);
uint64_t ah_uint(ah_case *tc, uint64_t lo, uint64_t hi);
/* Requires GCC or Clang on a target with 128-bit integer support. */
__int128 ah_int128(ah_case *tc, __int128 lo, __int128 hi);
#if defined(__BITINT_MAXWIDTH__) && __BITINT_MAXWIDTH__ >= 192
typedef signed _BitInt(192) ah_i192;
ah_i192 ah_int192(ah_case *tc, ah_i192 lo, ah_i192 hi);
#endif
bool ah_bool(ah_case *tc, double probability);
/* Return the number of elements written. Provide space for maximum elements.
   A variable length uses a separate allowance of 65 continuation markers per case. */
unsigned ah_int_list(ah_case *tc, unsigned minimum, unsigned maximum,
                     int64_t lo, int64_t hi, int64_t *values);
unsigned ah_uint_list(ah_case *tc, unsigned minimum, unsigned maximum,
                      uint64_t lo, uint64_t hi, uint64_t *values);
/* Return immediately from the callback with return ah_reject(tc).
   A rejected draw consumes randomness but no valid-case allowance. */
bool ah_reject(ah_case *tc);
ah_result ah_check_filtered(ah_property property, void *ctx, uint64_t seed,
                            unsigned cases, bool suppress_filter);
ah_result ah_check(ah_property property, void *ctx, uint64_t seed, unsigned cases);
ah_result ah_replay(ah_property property, void *ctx, const char *blob);
#endif
