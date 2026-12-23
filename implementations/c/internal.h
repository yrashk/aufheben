#ifndef AUFHEBEN_C_INTERNAL_H
#define AUFHEBEN_C_INTERNAL_H
#include "hegel.h"
#if defined(__BITINT_MAXWIDTH__) && __BITINT_MAXWIDTH__ >= 192
#define AH_BITS 192
typedef ah_i192 wide;
typedef unsigned _BitInt(192) uwide;
#else
#define AH_BITS 128
typedef __int128 wide;
typedef __uint128_t uwide;
#endif
double ah_continue_probability(unsigned minimum, unsigned maximum);

/* Optional instrumentation for the trace worker. Called after the property. */
typedef void (*ah_observer)(void *, const char *, enum ah_status, bool);
ah_result ah_check_traced(ah_property property, void *ctx, uint64_t seed,
                          unsigned cases, bool suppress_filter, ah_observer observe);
#endif
