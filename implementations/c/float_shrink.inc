/* Scalar finite float reduction. Raw words determine cache membership
   and simplicity. Only the property sees the width-adjusted value. */
typedef struct {
    float_field domain;
    double best;
    u64 *seen;
    size_t used, capacity;
    unsigned improvements;
    bool invalid;
    ah_property property;
    void *ctx;
    ah_observer observe;
} float_search;

static u64 reverse_fraction(unsigned exponent, u64 mantissa) {
    unsigned n = exponent<=1023 ? 52 : exponent<1075 ? 1075-exponent : 0;
    u64 reversed = 0;
    for (unsigned i=0; i<n; i++)
        reversed = (reversed<<1) | ((mantissa>>i)&1);
    return ((mantissa>>n)<<n) | reversed;
}

static u64 float_index(double x) {
    if (x<0x1p56 && x==floor(x)) return (u64)x;
    u64 bits = float_bits(x);
    unsigned e = bits>>52;
    u64 rank = e>=1023 ? e-1023 : 2046-e;
    return (UINT64_C(1)<<63) | (rank<<52) |
           reverse_fraction(e,bits & ((UINT64_C(1)<<52)-1));
}

static double indexed_float(u64 index) {
    if (!(index>>63)) return (double)(index & ((UINT64_C(1)<<56)-1));
    unsigned rank = (index>>52)&2047;
    unsigned e = rank<=1023 ? rank+1023 : 2046-rank;
    return from_word(((u64)e<<52) | reverse_fraction(e,index & ((UINT64_C(1)<<52)-1)));
}

static __uint128_t float_order(double x) {
    return (__uint128_t)float_index(fabs(x))*2 + (float_bits(x)>>63);
}

static enum ah_status float_trial(float_search *s, double x) {
    ah_case trial = {.replay=true,.limit=1};
    trial.tape[0] = (choice){.real=true,.value=float_bits(x)};
    bool pass = s->property(&trial,s->ctx);
    if (trial.invalid || trial.used!=1) return AH_INVALID;
    return trial.rejected ? AH_REJECT : pass ? AH_PASS : AH_FAIL;
}

static bool float_attempt(float_search *s, double x, bool mutation) {
    if (s->invalid || s->improvements>=500 || !isfinite(x) || !float_valid(&s->domain,x))
        return false;
    u64 bits=float_bits(x);
    if (bits==float_bits(s->best)) return true;
    bool lower=float_order(x)<float_order(s->best);
    if (!lower && !mutation) return false;
    for (size_t i=0; i<s->used; i++)
        if (s->seen[i]==bits) return false;
    if (s->used==s->capacity) {
        size_t size=s->capacity*2;
        u64 *seen=realloc(s->seen,size*sizeof(*seen));
        if (!seen) {
            s->invalid=true;
            return false;
        }
        s->seen=seen;
        s->capacity=size;
    }
    s->seen[s->used++]=bits;
    enum ah_status status=float_trial(s,x);
    bool accepted=lower && status==AH_FAIL;
    if (s->observe) s->observe(s->ctx,"shrink",status,accepted);
    if (accepted) {
        s->improvements++;
        s->best=x;
    }
    return accepted;
}

static void float_bisect(float_search *s, u64 high, double sign, bool integral, double rest) {
    u64 low=0, mid=0;
    while (high && s->improvements<500 && !s->invalid) {
        u64 before=float_bits(s->best);
        double x=integral ? (double)mid+rest : indexed_float(mid);
        bool better=float_attempt(s,sign*x,false);
        if (integral) better=before!=float_bits(s->best);
        if (better) high=mid;
        else low=mid;
        if (high-low<=1) break;
        mid=low+(high-low)/2;
    }
}

static void float_rounds(float_search *s, double simplest, double nonzero) {
    float_attempt(s,simplest,false);
    if (s->best!=0.) float_attempt(s,nonzero,false);
    if (signbit(s->best)) float_attempt(s,-s->best,false);
    if (s->best==0.) return;
    double sign=copysign(1.,s->best), start=fabs(s->best);
    for (int power=10; power>=0; power--) {
        double scale=1<<power;
        double pair[]={floor(start*scale)/scale,ceil(start*scale)/scale};
        for (int j=0; j<2; j++)
            if (float_index(pair[j])<float_index(start))
                float_attempt(s,sign*pair[j],false);
    }
    float_bisect(s,float_index(fabs(s->best)),sign,false,0.);
    if (fabs(s->best)>=0x1p53) return;
    double whole;
    double rest=modf(fabs(s->best),&whole);
    float_bisect(s,(u64)whole,sign,true,rest);
}

static bool reduce_float(ah_case *tc, ah_property property, void *ctx, ah_observer observe) {
    choice *first=&tc->tape[0];
    float_search s={.property=property,.ctx=ctx,.observe=observe,.capacity=64,
                    .best=from_word(first->value),
                    .domain={.width=tc->float_width,.lo=from_word(first->lo),.hi=from_word(first->hi)}};
    if (fabs(s.best)>=0x1p53 || !isfinite(s.best)) return true;
    for (int i=0; i<5; i++) {
        if (float_trial(&s,s.best)!=AH_FAIL) return false;
        if (observe) observe(ctx,"unreported",AH_FAIL,false);
    }
    s.seen=malloc(s.capacity*sizeof(*s.seen));
    if (!s.seen) return false;
    s.seen[s.used++]=first->value;
    double simplest=simple_float(&s.domain), nonzero=NAN;
    double tiny=s.domain.width==32 ? FLT_TRUE_MIN : DBL_TRUE_MIN;
    if (s.domain.hi>=tiny) {
        float_field pos={.lo=fmax(s.domain.lo,tiny),.hi=s.domain.hi};
        nonzero=simple_float(&pos);
    }
    if (s.domain.lo<=-tiny) {
        float_field neg={.lo=s.domain.lo,.hi=fmin(s.domain.hi,-tiny)};
        double x=simple_float(&neg);
        if (isnan(nonzero) || float_order(x)<float_order(nonzero)) nonzero=x;
    }
    while (!s.invalid && s.improvements<500) {
        u64 before=float_bits(s.best);
        float_rounds(&s,simplest,nonzero);
        if (before!=float_bits(s.best)) continue;
        /* Global ranks interleave signs. Higher probes may fail but
           cannot improve the tape. Skip the gap before fractional ranks. */
        __uint128_t base=float_order(s.best);
        for (int d=1; d<=5; d++) for (int j=0; j<2; j++) {
            if (j && base<(unsigned)d) continue;
            __uint128_t rank=j ? base-d : base+d;
            if (rank<float_order(simplest)) continue;
            u64 index=rank>>1;
            if (index>=(UINT64_C(1)<<56) && !(index>>63)) continue;
            double x=indexed_float(index);
            float_attempt(&s,(rank&1) ? -x : x,true);
        }
        if (before==float_bits(s.best)) break;
    }
    free(s.seen);
    first->value=float_bits(s.best);
    return !s.invalid;
}
