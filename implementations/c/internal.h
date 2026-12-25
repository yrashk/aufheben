#ifndef AUFHEBEN_C_INTERNAL_H
#define AUFHEBEN_C_INTERNAL_H
#include "hegel.h"
#include <math.h>
#include <string.h>
#ifdef AH_HAS_INT1088
#define AH_BITS 1088
typedef ah_i1088 wide;
typedef unsigned _BitInt(1088) uwide;
#elif defined(__BITINT_MAXWIDTH__) && __BITINT_MAXWIDTH__ >= 192
#define AH_BITS 192
typedef ah_i192 wide;
typedef unsigned _BitInt(192) uwide;
#else
#define AH_BITS 128
typedef __int128 wide;
typedef __uint128_t uwide;
#endif
/* Ranking operates on distances from the clamped target. A narrow
   one-sided interval can have an origin much larger than its span. */
static inline bool ah_rankable(wide lo, wide hi) {
    return (lo >= INT64_MIN && hi <= UINT64_MAX) || (uwide)hi - (uwide)lo <= UINT64_MAX;
}

/* Replay integers can be wider than the generation type. Each byte adds
   at most three decimal digits, plus a sign and the string terminator. */
typedef char ah_decimal[3*AH_TAPE_BYTES+2];
bool ah_integer_prefix(const char *blob, ah_decimal *values, unsigned count, ah_result *out);

typedef struct {
    int width;
    double lo, hi, value;
    uint64_t raw, projected;
} float_field;

static inline uint64_t float_bits(double x) {
    uint64_t bits;
    memcpy(&bits,&x,sizeof bits);
    return bits;
}

/* Generator bounds distinguish the two zeros. Tuple predicates tie them. */
static inline bool earlier(double x, double y) {
    return x < y || (x == y && signbit(x) && !signbit(y));
}

bool ah_draw_float(ah_case *tc, float_field *f);
double ah_continue_probability(unsigned minimum, unsigned maximum);

/* Optional instrumentation for the trace worker. Called after the property. */
typedef void (*ah_observer)(void *, const char *, enum ah_status, bool);
ah_result ah_check_traced(ah_property property, void *ctx, uint64_t seed,
                          unsigned cases, bool suppress_filter, ah_observer observe);

/* Generator spans in preorder. A map encloses its integer generator.
   Each subtree covers contiguous ranges of spans and raw choices. */
enum { AH_MAX_SPANS = 2048 };
typedef struct {
    unsigned first, width, end;
    char kind;
} ah_span;
typedef struct {
    ah_span spans[AH_MAX_SPANS];
    double probability[64];
    unsigned float_width[64];
    unsigned count, leaves;
} ah_product;

ah_result ah_check_product(const ah_product *plan, ah_property property, void *ctx,
                           uint64_t seed, unsigned cases, ah_observer observe);
#endif
