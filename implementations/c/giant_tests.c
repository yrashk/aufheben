#include "hegel.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

#ifdef AH_HAS_INT1088
typedef struct { ah_i1088 base, lo, hi, value; int direction, floor; } probe;

static bool filtered(ah_case *tc, void *context) {
    probe *p = context;
    p->value = ah_int1088(tc, p->lo,p->hi);
    int distance = (p->value-p->base)*p->direction;
    if (distance%3) return ah_reject(tc);
    return distance < p->floor;
}

static bool full(ah_case *tc, void *context) {
    ah_i1088 high = (ah_i1088)(~(unsigned _BitInt(1088))0 >> 1);
    for (int i=0; i<64; i++) {
        ah_i1088 x = i%2 ? high : -high-1;
        assert(ah_int1088(tc,x,x) == x);
    }
    return context != NULL;
}

static bool mixed(ah_case *tc, void *context) {
    // Exercise a near-capacity recording before and after compression.
    uint64_t word = 13;
    for (int i=0; i<64; i++) {
        unsigned _BitInt(1088) bits = 0;
        for (int j=0; j<17; j++) {
            word = word*6364136223846793005ULL+1;
            bits = (bits << 64) | word;
        }
        ah_i1088 x = (ah_i1088)bits;
        assert(ah_int1088(tc,x,x) == x);
    }
    return context != NULL;
}
#endif

int main(void) {
#ifdef AH_HAS_INT1088
    for (int sign=-1; sign<=1; sign+=2) {
        probe p = {.base=sign*((ah_i1088)1 << 1024), .direction=sign, .floor=2};
        p.lo = sign < 0 ? p.base - 256 : p.base;
        p.hi = p.lo + 256;
        ah_result r = ah_check(filtered,&p,42,40);
        assert(r.status == AH_FAIL && p.value == p.base+sign*3);
        assert(ah_replay(filtered,&p,r.blob).status == AH_FAIL);
        p.floor = 4;
        assert(ah_replay(filtered,&p,r.blob).status == AH_PASS);
    }
    ah_property tests[] = {full,mixed};
    for (int i=0; i<2; i++) {
        ah_result r = ah_check(tests[i],NULL,0,1);
        assert(r.status == AH_FAIL);
        if (i) assert(strlen(r.blob) > 11000);
        ah_result replay = ah_replay(tests[i],&i,r.blob);
        assert(replay.status == AH_PASS && !strcmp(r.blob,replay.blob));
    }
    puts("1088-bit callbacks and recordings passed");
#else
    puts("1088-bit callback subset unavailable");
#endif
}
