/* Pinned state.rs:1104-1256. Beyond signed 128 bits, even a two-value
   interval uses the big integer category weights and byte stream. */
static unsigned bit_count(uwide n) {
    unsigned bits = 0;
    for (; n; n >>= 1) bits++;
    return bits;
}

static uwide at_most(stream *s, uwide room) {
    unsigned bits = bit_count(room);
    if (!bits) return 0;
    uwide mask = ~(uwide)0 >> (AH_BITS-bits);
    for (;;) {
        uwide value = 0;
        for (unsigned i=0; i<bits; i+=8)
            value |= (uwide)(uint8_t)(word(s) >> 32) << i;
        value &= mask;
        if (value <= room) return value;
    }
}

static wide big_sample(ah_case *tc, wide lo, wide hi, double x) {
    stream *s = &tc->rng;
    uwide span = (uwide)hi - (uwide)lo;
    double cut = tc->weights[0];
    if (x < cut) {
        wide ends[] = {lo, hi, lo+1, hi-1};
        return ends[index_of(s, span < 3 ? (unsigned)span + 1 : 4)];
    }
    pool p = {.lo=lo, .hi=hi};
    cut += tc->weights[1];
    if (x < cut) {
        special(&p);
        if (p.n) return p.items[index_of(s, p.n)];
    }
    if (x < cut + tc->weights[2]) {
        unsigned bits = bit_count(span);
        for (unsigned i=1; i<=bits && i<=128; i++) {
            wide v = (wide)1 << i;
            add(&p,-v);
            add(&p,v);
        }
        if (p.n) return p.items[index_of(s, p.n)];
    }
    wide center = lo > 0 ? lo : hi < 0 ? hi : 0;
    uwide below = (uwide)center - (uwide)lo, above = (uwide)hi - (uwide)center;
    uwide limit = below > above ? below : above;
    /* state.rs clamps spans too large for binary64 before the CDF. */
#if AH_BITS > 1024
    const uwide max_double = (uwide)((1ULL << 53) - 1) << 971;
    double top = limit > max_double ? 0x1.fffffffffffffp1023 : (double)limit;
#else
    double top = (double)limit;
#endif
    double m = quantile(s,0,top,NULL);
    unsigned bits = bit_count(limit);
    unsigned width = m < 1 ? 0 : (unsigned)log2(m)+1;
    if (width > bits) width = bits;
    uwide magnitude = 0;
    if (width) {
        uwide base = (uwide)1 << (width-1);
        magnitude = base + at_most(s, width < bits ? base-1 : limit-base);
    }
    bool negative = magnitude <= below && (magnitude > above || (word(s)>>63));
    return (wide)(negative ? (uwide)center-magnitude : (uwide)center+magnitude);
}
