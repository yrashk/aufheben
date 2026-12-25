#include "internal.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static bool monotone(ah_case *tc, void *ctx) {
    int64_t v = ah_int(tc, -100, 100);
    int64_t *pair = ctx;
    pair[0] = v;
    return v < pair[1];
}

static bool mixed(ah_case *tc, void *ctx) {
    bool a = ah_bool(tc, 1);
    bool b = ah_bool(tc, 0);
    int64_t x = ah_int(tc, INT64_MIN, INT64_MIN);
    int64_t y = ah_int(tc, INT64_MAX, INT64_MAX);
    *(bool *)ctx = a && !b && x == INT64_MIN && y == INT64_MAX;
    return false;
}

static bool packet(ah_case *tc, void *ctx) {
    int count = ah_int(tc, 0, 10);
    int *input = ctx;
    input[0] = count;
    for (int i = 1; i <= count; i++) input[i] = ah_int(tc, 0, 10);
    return count == 0;
}

static bool boundary(ah_case *tc, void *ctx) {
    (void)ctx;
    int64_t x = ah_int(tc, INT64_MIN, INT64_MAX);
    int64_t y = ah_int(tc, x, INT64_MAX);
    return y >= x;
}

static bool too_many(ah_case *tc, void *ctx) {
    (void)ctx;
    for (int i = 0; i < 65; i++) ah_bool(tc, .5);
    return true;
}

static bool bad_range(ah_case *tc, void *ctx) {
    (void)ctx;
    ah_int(tc, 1, -1);
    return true;
}

typedef struct { int lo, hi, divisor; } filter;

static bool multiple(ah_case *tc, void *context) {
    filter *f = context;
    if (ah_int(tc, f->lo, f->hi) % f->divisor) return ah_reject(tc);
    return true;
}

static bool positive_fails(ah_case *tc, void *context) {
    (void)context;
    int x = ah_int(tc, 0, 10);
    if (!x) return ah_reject(tc);
    return false;
}

static void rejection_tests(void) {
    filter six = {-100, 100, 6}, twenty_one = {-100, 100, 21};
    ah_result r = ah_check(multiple, &six, 12, 11);
    assert(r.status == AH_FILTER_TOO_MUCH && r.cases == 59 && r.rejected == 50);
    r = ah_check(multiple, &twenty_one, 28, 11);
    assert(r.status == AH_PASS && r.cases == 69 && r.rejected == 58);
    filter never = {1, 1, 2}, rare = {1, 1000, 1000};
    r = ah_check_filtered(multiple, &never, 7, 11, true);
    assert(r.status == AH_UNSATISFIABLE && r.cases == 459 && r.rejected == r.cases);
    r = ah_check_filtered(multiple, &rare, 7, 11, true);
    assert(r.status == AH_PASS && r.cases == 661 && r.rejected == 659);
    r = ah_check(positive_fails, NULL, 42, 10);
    assert(r.status == AH_FAIL && r.rejected >= 1);
    assert(!strcmp(r.blob, "AAEAAAAACgEAAAAB"));
    assert(ah_replay(positive_fails, NULL, "AAEAAAAACgEAAAAA").status == AH_REJECT);
}

static void compressed_replay(void) {
    // Both inputs start with a recording of -1. The second member
    // encodes zero or carries a broken checksum, respectively.
    const char *valid[] = {
        "AXicY2QAAi5GIPEfAAFWAQx4nGNkAAIuRhAJAABXAA0=",
        "AXicY2QAAi5GIPEfAAFWAQx4nGNkAAIuRiDxHwABVgEN"
    };
    for (unsigned i = 0; i < 2; ++i) {
        int64_t pair[] = {0, -1};
        ah_result r = ah_replay(monotone, pair, valid[i]);
        assert(r.status == AH_FAIL && pair[0] == -1);
        assert(!strcmp(r.blob, "AAEAAAAACgEAAAD/"));
        pair[1] = 0;
        assert(ah_replay(monotone, pair, valid[i]).status == AH_PASS);
    }
    // A second member cannot rescue a bad checksum or finish a short record.
    int64_t untouched[] = {42, 0};
    assert(ah_replay(monotone, untouched,
        "AXicY2QAAi5GIPEfAAFWAQ14nGNkAAIuRiDxHwABVgEM").status == AH_INVALID);
    assert(ah_replay(monotone, untouched,
        "AXicY2QAAi5GIAEAAEoADXic+w8AAQABAA==").status == AH_INVALID);
    assert(untouched[0] == 42);
}

static bool filtered_window(ah_case *tc, void *ctx) {
    int64_t *x = ctx;
    *x = ah_int(tc, -63, 63);
    if (*x % 2) return ah_reject(tc);
    return *x < 31;
}

static bool shifted_multiple(ah_case *tc, void *ctx) {
    int64_t *x = ctx;
    *x = ah_int(tc, 0, 4);
    if ((*x + 2) % 3) return ah_reject(tc);
    return *x + 2 < 3;
}

static void scalar_history(void) {
    int64_t x;
    // The rejected midpoints 2 and 3 cannot rule out the smaller failure 1.
    ah_result shifted = ah_check(shifted_multiple, &x, 4, 1);
    assert(shifted.status == AH_FAIL && x == 1 && !strcmp(shifted.blob, "AAEAAAAACgEAAAAB"));
    ah_result short_run = ah_check(filtered_window, &x, 306251199, 3);
    assert(short_run.status == AH_PASS && short_run.cases == 7 && short_run.rejected == 4);
    ah_result full = ah_check(filtered_window, &x, 306251199, 4);
    assert(full.status == AH_FAIL && full.cases == 8 && full.rejected == 4);
    assert(x == 32 && !strcmp(full.blob, "AAEAAAAACgEAAAAg"));
    assert(ah_replay(filtered_window, &x, full.blob).status == AH_FAIL && x == 32);
}

static bool filtered_list(ah_case *tc, void *ctx) {
    (void)ctx;
    int64_t xs[2];
    unsigned n = ah_int_list(tc,1,2,-3,3,xs);
    assert(n == 1 || n == 2);
    int64_t total = 0;
    for (unsigned i=0; i<n; i++) {
        assert(-3 <= xs[i] && xs[i] <= 3);
        total += xs[i];
    }
    if (total%2) return ah_reject(tc);
    return true;
}

static bool sum_below(ah_case *tc, void *ctx) {
    unsigned *settings = ctx;
    int64_t xs[64], total = 0;
    unsigned n = ah_int_list(tc,1,settings[0],0,9,xs);
    for (unsigned i=0; i<n; i++) total += xs[i];
    return total < settings[1];
}

static bool full_list(ah_case *tc, void *ctx) {
    (void)ctx;
    int64_t xs[64], x = INT64_C(1) << 62;
    unsigned n = ah_int_list(tc,0,64,x,x,xs);
    for (unsigned i=0; i<n; i++) assert(xs[i] == x);
    return n != 64;
}

static bool filtered_pair(ah_case *tc, void *ctx) {
    int64_t *data = ctx;
    ah_int_list(tc,2,2,0,9,data);
    int64_t sum = data[0]+data[1];
    if (sum % 2) return ah_reject(tc);
    return sum != data[2];
}

typedef struct {
    int64_t lo, hi, target, divisor, xs[2];
} signed_window;

static bool signed_pair(ah_case *tc, void *ctx) {
    signed_window *p = ctx;
    ah_int_list(tc,2,2,p->lo,p->hi,p->xs);
    __int128 sum = (__int128)p->xs[0] + p->xs[1];
    if (sum % p->divisor) return ah_reject(tc);
    return sum != p->target;
}

static void signed_pair_tests(void) {
    signed_window p = {.lo=-(INT64_C(1)<<59), .hi=(INT64_C(1)<<58)+1,
                       .target=1-(INT64_C(1)<<58), .divisor=3};
    assert(ah_check(signed_pair,&p,20,3).status == AH_PASS);
    ah_result failure = ah_check(signed_pair,&p,20,4);
    assert(failure.status == AH_FAIL && failure.cases == 6 && failure.rejected == 2);
    assert(p.xs[0] == 0 && p.xs[1] == p.target);
    assert(ah_replay(signed_pair,&p,failure.blob).status == AH_FAIL);
    p.target = -(INT64_C(1)<<58);
    assert(ah_replay(signed_pair,&p,failure.blob).status == AH_PASS);
    p.divisor = 2;
    ah_result rejected = ah_replay(signed_pair,&p,failure.blob);
    assert(rejected.status == AH_REJECT && rejected.rejected == 1);
    assert(!strcmp(rejected.blob,failure.blob));
    p.lo = p.target+2;
    assert(ah_replay(signed_pair,&p,failure.blob).status == AH_INVALID);

    p = (signed_window){.lo=-9, .hi=9, .target=-6, .divisor=2};
    failure = ah_check(signed_pair,&p,0,5);
    assert(failure.status == AH_FAIL && p.xs[0] == 0 && p.xs[1] == -6);
    assert(!strcmp(failure.blob,"AXicY2IAAi5GBjj1CwAB/wET"));
}

static void list_tests(void) {
    signed_pair_tests();
    int64_t data[] = {0,0,16};
    assert(ah_check(filtered_pair,data,0,4).status == AH_PASS);
    ah_result pair = ah_check(filtered_pair,data,0,5);
    assert(pair.status == AH_FAIL && pair.cases == 8 && pair.rejected == 3);
    assert(data[0] == 7 && data[1] == 9);
    assert(!strcmp(pair.blob,"AAIAAAAACgEAAAAHAAoBAAAACQ=="));
    assert(ah_replay(filtered_pair,data,pair.blob).status == AH_FAIL);
    data[2] = 18;
    assert(ah_replay(filtered_pair,data,pair.blob).status == AH_PASS);

    ah_result r = ah_check(filtered_list,NULL,0,11);
    assert(r.status == AH_PASS && r.cases == 20 && r.rejected == 9);
    unsigned settings[] = {2,3};
    const char *prefix = "AAQAAAABAQAKAQAAAAEBAQAKAQAAAAI=";
    r = ah_replay(sum_below,settings,prefix);
    assert(r.status == AH_FAIL && !strcmp(r.blob,"AXicY2VgYGBkZOBiBNNQBhMjAwAB8QAk"));
    settings[1]++;
    assert(ah_replay(sum_below,settings,r.blob).status == AH_PASS);
    settings[0]++;
    assert(ah_replay(sum_below,settings,prefix).status == AH_INVALID);
    settings[0] = 6;
    const char *dynamic = "AXicNcbJCQBACATBnj18COafriDOq6oAidS4Oc51nvOdEA0OJwBy";
    r = ah_replay(sum_below,settings,dynamic);
    assert(r.status == AH_FAIL && !strcmp(r.blob,dynamic));
    settings[0] = 32;
    assert(ah_check(sum_below,settings,0,1).status != AH_INVALID);
    const char *full = "AXic7ccxEQAACAOx78ahCms4Z8NEmy0LSHTxJs9zo3Pf0xWD";
    r = ah_replay(full_list,NULL,full);
    assert(r.status == AH_FAIL && !strcmp(r.blob,full));
    settings[0] = 65;
    assert(ah_check(sum_below,settings,0,1).status == AH_INVALID);
}

typedef struct { int calls, threshold; bool filter; } interval;

static bool dependent(ah_case *tc, void *ctx) {
    interval *settings = ctx;
    int64_t a = ah_int(tc,0,4), b = ah_int(tc,0,4);
    int64_t x = ah_int(tc,a < b ? a : b,a < b ? b : a);
    settings->calls++;
    if (settings->filter && x%2) return ah_reject(tc);
    if (!settings->filter && settings->calls == 10) assert(a == 2 && b == 1 && x == 2);
    if (!settings->filter && settings->calls == 11) assert(a == 1 && b == 1 && x == 1);
    return x < settings->threshold;
}

static void dependent_tests(void) {
    interval settings = {.threshold=5};
    assert(ah_check(dependent,&settings,0,11).status == AH_PASS && settings.calls == 11);
    settings.filter = true;
    ah_result r = ah_check(dependent,&settings,0,11);
    assert(r.status == AH_PASS && r.cases == 17 && r.rejected == 6);
    const char *saved = "AXicY2YAAi5GIMEMoRghFBMAAkUAKw==";
    settings.threshold = 2;
    r = ah_replay(dependent,&settings,saved);
    assert(r.status == AH_FAIL && !strcmp(r.blob,saved));
    settings.threshold++;
    assert(ah_replay(dependent,&settings,saved).status == AH_PASS);
    // A saved [1,1,2] must not receive the repair used for a copy proposal.
    assert(ah_replay(dependent,&settings,"AXicY2YAAi5GIMGIQjEBAAInACk=").status == AH_INVALID);
}

static bool unsigned_filter(ah_case *tc, void *ctx) {
    uint64_t edge = UINT64_C(1) << 63;
    uint64_t x = ah_uint(tc,edge-1,edge+24);
    if (x%2) return ah_reject(tc);
    return x < *(uint64_t *)ctx;
}

static bool unsigned_interval(ah_case *tc, void *ctx) {
    (void)ctx;
    uint64_t a = ah_uint(tc,0,UINT64_MAX);
    uint64_t b = ah_uint(tc,0,UINT64_MAX);
    uint64_t lo = a < b ? a : b, hi = a < b ? b : a;
    uint64_t x = ah_uint(tc,lo,hi);
    return lo <= x && x <= hi;
}

static bool unsigned_values(ah_case *tc, void *ctx) {
    (void)ctx;
    uint64_t xs[64];
    unsigned n = ah_uint_list(tc,64,64,0,UINT64_MAX,xs);
    for (unsigned i=0; i<n; i++) assert(xs[i] == UINT64_MAX);
    return false;
}

static void unsigned_tests(void) {
    assert(ah_check(unsigned_interval,NULL,42,200).status == AH_PASS);
    uint64_t edge = UINT64_C(1) << 63;
    ah_result r = ah_check(unsigned_filter,&edge,0,11);
    assert(r.status == AH_FAIL && !strcmp(r.blob,"AXicY2QAAi5OBjhoYAAAAicAlQ=="));
    assert(ah_replay(unsigned_filter,&edge,r.blob).status == AH_FAIL);
    edge++;
    assert(ah_replay(unsigned_filter,&edge,r.blob).status == AH_PASS);
    int64_t pair[] = {0,1};
    assert(ah_replay(monotone,pair,r.blob).status == AH_INVALID);
    const char *full = "AXic7cexDQAACMMwVriK/5+CDn2iUjJE8paa1s5BCJP4dcIDHw==";
    r = ah_replay(unsigned_values,NULL,full);
    assert(r.status == AH_FAIL && !strcmp(r.blob,full));
}

static bool wide_interval(ah_case *tc, void *ctx) {
    __int128 hi = (__int128)((~(__uint128_t)0) >> 1);
    __int128 a = ah_int128(tc,-hi-1,hi);
    __int128 b = ah_int128(tc,-hi-1,hi);
    __int128 x = ah_int128(tc,a < b ? a : b,a < b ? b : a);
    if (!ctx) return (a <= x && x <= b) || (b <= x && x <= a);
    assert(a == -hi-1 && b == hi);
    return x < *(__int128 *)ctx;
}

static bool tail_value(ah_case *tc, void *ctx) {
    __int128 word = (__int128)1 << 64;
    *(__int128 *)ctx = ah_int128(tc,-2*word,-word-1);
    return true;
}

static void wide_tests(void) {
    assert(ah_check(wide_interval,NULL,13,200).status == AH_PASS);
    __int128 threshold = (__int128)1 << 100;
    const char *tape = "AXicZcpBCgAABETRKTul5sbcHGWFt/x9QVPiiam5OdTOyALOQBBP";
    ah_result r = ah_replay(wide_interval,&threshold,tape);
    assert(r.status == AH_FAIL && !strcmp(r.blob,tape));
    threshold++;
    assert(ah_replay(wide_interval,&threshold,tape).status == AH_PASS);
    __int128 value;
    assert(ah_check(tail_value,&value,UINT64_C(6746062367690146711),1).status == AH_PASS);
    assert(value == -(__int128)2668435765442430156 * 10 - 8);
}

#if defined(__BITINT_MAXWIDTH__) && __BITINT_MAXWIDTH__ >= 192
static bool seams(ah_case *tc, void *ctx) {
    ah_i192 edge = (ah_i192)1 << 127;
    ah_i192 x = ah_int192(tc,edge-1,edge);
    return x < *(ah_i192 *)ctx;
}

static bool extremes(ah_case *tc, void *ctx) {
    ah_i192 hi = (ah_i192)(~(unsigned _BitInt(192))0 >> 1);
    ah_i192 a = ah_int192(tc,-hi-1,hi);
    ah_i192 b = ah_int192(tc,-hi-1,hi);
    return !ctx || a != -hi-1 || b != hi;
}

static bool long_tape(ah_case *tc, void *ctx) {
    ah_i192 x = (ah_i192)1 << 190;
    for (int i=0; i<64; i++) assert(ah_int192(tc,x+i,x+i) == x+i);
    return ctx != NULL;
}

typedef struct { int sign, floor; ah_i192 raw; } reflected_case;

static bool distant(ah_case *tc, void *ctx) {
    reflected_case *c = ctx;
    ah_i192 origin = ((ah_i192)1 << 190) + 1;
    c->raw = c->sign == 1 ? ah_int192(tc,origin,origin+24) : ah_int192(tc,-origin-24,-origin);
    ah_i192 distance = c->sign * c->raw - origin;
    if (distance % 2) return ah_reject(tc);
    return distance < c->floor;
}

static void cardinality_tests(void) {
    for (int sign=-1; sign<=1; sign+=2) {
        reflected_case c = {sign,2,0};
        ah_result result = ah_check(distant,&c,0,4);
        assert(result.status == AH_FAIL && c.raw == sign * (((ah_i192)1 << 190)+3));
        assert(ah_replay(distant,&c,result.blob).status == AH_FAIL);
        c.floor++;
        assert(ah_replay(distant,&c,result.blob).status == AH_PASS);
    }
    ah_i192 edge = (ah_i192)1 << 127;
    ah_result r = ah_check(seams,&edge,0,100);
    assert(r.status == AH_FAIL && !strcmp(r.blob,"AXicY2QAAi5BBgzQwAAAA3cAnQ=="));
    assert(ah_replay(seams,&edge,r.blob).status == AH_FAIL);
    edge++;
    assert(ah_replay(seams,&edge,r.blob).status == AH_PASS);
    assert(ah_check(extremes,NULL,0,300).status == AH_PASS);
    const char *tape = "AXicdcmxDQAACAIw4ugFfqufqwkrdG3gZcEa7mp9RiMYLw==";
    r = ah_replay(extremes,&edge,tape);
    assert(r.status == AH_FAIL && !strcmp(r.blob,tape));
    assert(ah_replay(seams,&edge,"AXicY2QAAi5JBpyggQEABUcApQ==").status == AH_INVALID);
    r = ah_check(long_tape,NULL,0,1);
    assert(r.status == AH_FAIL && ah_replay(long_tape,&edge,r.blob).status == AH_PASS);
}
#endif

static bool two_blocks(ah_case *tc, void *ctx) {
    unsigned *calls = ctx;
    int a = ah_int(tc,0,1);
    int b = ah_int(tc,0,0);
    int c = ah_int(tc,0,1);
    int d = ah_int(tc,1,2);
    if (++*calls == 11) {
        // Repair copied zero to the first neighbor in [1,2].
        assert(a == 0 && b == 0 && c == 0 && d == 2);
    }
    return true;
}

static void product_tests(void) {
    ah_product plan = {.count=7, .leaves=4, .spans={
        {0,4,7,'T'}, {0,2,4,'T'}, {0,1,3,'I'}, {1,1,4,'I'},
        {2,2,7,'T'}, {2,1,6,'I'}, {3,1,7,'I'}
    }};
    unsigned calls = 0;
    ah_result r = ah_check_product(&plan, two_blocks, &calls, 1, 11, NULL);
    assert(r.status == AH_PASS && calls == 11);
}

static bool forced_field(ah_case *tc, void *ctx) {
    bool flag = ah_bool(tc, 1);
    int x = ah_int(tc, 1, 9);
    return !flag || x != *(int *)ctx;
}

static bool forced_tail(ah_case *tc, void *ctx) {
    (void)ctx;
    return ah_int(tc, 1, 9) != 5 || ah_bool(tc, 0);
}

static void forced_tests(void) {
    int target = 6;
    const char *tape = "AAIAAAAACgEAAAAFAAoBAAAABg==";
    ah_result r = ah_replay(forced_field, &target, tape);
    assert(r.status == AH_FAIL && !strcmp(r.blob, "AAIAAAABAQAKAQAAAAY="));
    target = 7;
    assert(ah_replay(forced_field, &target, tape).status == AH_PASS);
    assert(ah_replay(forced_field, &target, "AAEAAAAACgEAAAAF").status == AH_INVALID);
    r = ah_replay(forced_tail, NULL, "AAEAAAAACgEAAAAF");
    assert(r.status == AH_FAIL && !strcmp(r.blob, "AAIAAAAACgEAAAAFAQA="));
}

typedef struct { int width; double target, observed; } float_window;

static bool subnormal(ah_case *tc, void *ctx) {
    float_window *w = ctx;
    w->observed = ah_float(tc, w->width, -0x1p-148, -0x1p-149);
    int n = ah_int(tc, 0, 9);
    bool tail = ah_bool(tc, .5);
    return w->observed != w->target || n != 6 || !tail;
}

static bool negative_zero(ah_case *tc, void *ctx) {
    (void)ctx;
    double x = ah_float(tc,32,-0.,-0.);
    return x==0 && signbit(x);
}

static bool invalid_float(ah_case *tc, void *ctx) {
    (void)ctx;
    ah_float(tc,32,0.,1.+0x1p-24);
    return true;
}

static bool half_window(ah_case *tc, void *ctx) {
    double x = ah_float(tc, 32, 0.0, 1.0);
    return x<=0 || x>*(double *)ctx;
}

static bool tiny_window(ah_case *tc, void *ctx) {
    (*(unsigned *)ctx)++;
    return ah_float(tc,32,0x1p-149,0x1p-148)!=0x1p-149;
}

static void float_callbacks(void) {
    double ceiling=.5;
    ah_result half=ah_check(half_window,&ceiling,0,2);
    assert(half.status==AH_FAIL && !strcmp(half.blob,"AAEAAAACAAAAAAAA4D8="));
    assert(ah_replay(half_window,&ceiling,half.blob).status==AH_FAIL);
    ceiling=.25;
    assert(ah_replay(half_window,&ceiling,half.blob).status==AH_PASS);
    unsigned calls=0;
    ah_result limited=ah_check(tiny_window,&calls,0,1);
    assert(limited.status==AH_FAIL && calls==2696);
    assert(!strcmp(limited.blob,"AAEAAAACAABgGsj0oTY="));
    float_window w = {32,-0x1p-149,0};
    ah_result found = ah_check(subnormal,&w,0,1);
    assert(found.status==AH_FAIL && found.cases==1);
    assert(!strcmp(found.blob,"AAMAAAACYZvQJJGGorYACgEAAAAGAQE="));
    assert(ah_replay(subnormal,&w,found.blob).status==AH_FAIL);
    w.target = -0x1p-148;
    assert(ah_replay(subnormal,&w,found.blob).status==AH_PASS);
    w.width = 64;
    w.target = -0x1p-149;
    assert(ah_replay(subnormal,&w,found.blob).status==AH_PASS);
    assert(w.observed == -0x1.2869124d09b61p-149);
    w.target = w.observed;
    ah_result restored = ah_replay(subnormal,&w,found.blob);
    assert(restored.status==AH_FAIL && !strcmp(restored.blob,found.blob));
    w.width = 16;
    assert(ah_check(subnormal,&w,0,1).status==AH_INVALID);
    assert(ah_check(invalid_float,NULL,0,1).status==AH_INVALID);
    assert(ah_check(negative_zero,NULL,42,100).status==AH_PASS);
}

int main(void) {
    float_callbacks();
    forced_tests();
    product_tests();
#if defined(__BITINT_MAXWIDTH__) && __BITINT_MAXWIDTH__ >= 192
    cardinality_tests();
#endif
    wide_tests();
    unsigned_tests();
    dependent_tests();
    list_tests();
    scalar_history();
    rejection_tests();
    compressed_replay();
    int64_t pair[] = {0, 17};
    ah_result r = ah_check(monotone, pair, 123, 100);
    assert(r.status == AH_FAIL && pair[0] == 17);
    assert(ah_replay(monotone, pair, r.blob).status == AH_FAIL);
    pair[1]++;
    ah_result passed = ah_replay(monotone, pair, r.blob);
    assert(passed.status == AH_PASS && !strcmp(passed.blob, r.blob));
    assert(ah_replay(monotone, pair, "AAEAAAAACgEAAAAB").status == AH_PASS && pair[0] == 1);
    assert(ah_replay(monotone, pair, "AAEAAAAACgEAAAA=").status == AH_INVALID);
    assert(ah_replay(monotone, pair, "!!!!").status == AH_INVALID);
    bool valid = false;
    r = ah_check(mixed, &valid, 99, 10);
    assert(r.status == AH_FAIL && valid);
    valid = false;
    assert(ah_replay(mixed, &valid, r.blob).status == AH_FAIL && valid);
    assert(ah_replay(monotone, pair, r.blob).status == AH_INVALID);
    int input[11] = {0};
    r = ah_check(packet, input, 275, 1);
    assert(r.status == AH_FAIL && input[0] == 1 && !input[1]);
    assert(!strcmp(r.blob, "AAIAAAAACgEAAAABAAoBAAAAAA=="));
    assert(ah_replay(packet, input, "AXicY2IAAi5GIMEIpQABDgAb").status == AH_FAIL);
    assert(input[0] == 1 && input[1] == 1);
    assert(ah_check(boundary, NULL, UINT64_MAX, 200).status == AH_PASS);
    assert(ah_check(bad_range, NULL, 0, 1).status == AH_INVALID);
    assert(ah_check(too_many, NULL, 0, 1).status == AH_INVALID);
    assert(ah_check(boundary, NULL, 0, 0).status == AH_INVALID);
    puts("C callback checks passed");
}
