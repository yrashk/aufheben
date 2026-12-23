#ifndef AUFHEBEN_C_INTERNAL_H
#define AUFHEBEN_C_INTERNAL_H
#include "hegel.h"
double ah_continue_probability(unsigned minimum, unsigned maximum);

/* Optional instrumentation for the trace worker. Called after the property. */
typedef void (*ah_observer)(void *, const char *, enum ah_status, bool);
ah_result ah_check_traced(ah_property property, void *ctx, uint64_t seed,
                          unsigned cases, bool suppress_filter, ah_observer observe);
#endif
