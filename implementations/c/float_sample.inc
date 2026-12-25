/* Native binary64 choices and width-dependent callback projection. */
#include <float.h>

/* Keep finite choices on the finite side of the midpoint. At and
   beyond the midpoint the fraction selects a new point in the domain.
   Equal endpoints win the clamp, including the sign of a zero bound. */
static double narrow_real(const float_field *f, double x) {
    if (fabs(x)<=FLT_MAX) return (float)x;
    if (fabs(x)<0x1.ffffffp127) return copysign(FLT_MAX,x);
    double lo = fmax(f->lo,-FLT_MAX), hi = fmin(f->hi,FLT_MAX);
    uint64_t mask = (UINT64_C(1)<<52)-1;
    double fraction = (double)(f->raw & mask) / (double)mask;
    double scaled = (hi-lo)*fraction;
    double mapped = lo + scaled;
    if (mapped<=lo) mapped = lo;
    if (mapped>=hi) mapped = hi;
    return (float)mapped;
}


static double from_word(u64 bits) {
    double x;
    memcpy(&x,&bits,sizeof x);
    return x;
}

static bool float_valid(const float_field *f, double x) {
    if (isnan(x)) return isinf(f->lo) && isinf(f->hi);
    return !earlier(x,f->lo) && !earlier(f->hi,x) &&
           (f->width==64 || x==0 || fabs(x)>=FLT_TRUE_MIN);
}

static double simple_float(const float_field *f) {
    if (f->lo<=0 && f->hi>=0) return f->hi==0 ? f->hi : 0.;
    bool neg = f->hi<0;
    double a = neg ? -f->hi : f->lo, b = neg ? -f->lo : f->hi;
    double x = ceil(a);
    if (x>b) {
        /* Prefer a power of two, then the shortest fractional suffix. */
        u64 bits = float_bits(b);
        while ((bits & ((UINT64_C(1)<<52)-1)) && (bits & (bits-1))>=float_bits(a))
            bits &= bits-1;
        x = from_word(bits);
    }
    return neg ? -x : x;
}

static bool coin64(stream *r) { return word(r)>>63; }

/* Inclusive multiply-high sampling uses another word only in the
   correction interval. Even a singleton consumes its first word. */
static u64 between64(stream *r, u64 a, u64 b) {
    u64 n = b-a+1;
    __uint128_t product = (__uint128_t)word(r)*n;
    if ((u64)product > -n) product += ((__uint128_t)word(r)*n)>>64;
    return a+(product>>64);
}

static double float_pick(stream *r, const float_field *f, double *xs, int n) {
    int count = 0;
    for (int i=0; i<n; i++) {
        if (!float_valid(f,xs[i])) continue;
        int j=0;
        while (j<count && float_bits(xs[j])!=float_bits(xs[i])) j++;
        if (j==count) xs[count++] = xs[i];
    }
    return count ? xs[index_of(r,count)] : NAN;
}

static double endpoint_next(double x, int width) {
    if (width==32) return nextafterf((float)x,INFINITY);
    return x==0 && signbit(x) ? 0. : nextafter(x,INFINITY);
}

static u64 magnitude_bits(double x, int width) {
    if (width==64) return float_bits(x);
    float y = (float)x;
    uint32_t bits;
    memcpy(&bits,&y,sizeof bits);
    return bits;
}

static double magnitude_value(u64 x, int width) {
    if (width==64) return from_word(x);
    uint32_t bits = x;
    float y;
    memcpy(&y,&bits,sizeof y);
    return y;
}

static unsigned bit_length(u64 x) {
    return x ? 64-__builtin_clzll(x) : 0;
}

/* Return NaN when this category has no eligible positive magnitude.
   Category 16 is the default logarithmic draw over all binary64 words. */
static double magnitude_sample(stream *r, int category, int width, double a, double b) {
    int m = width==32 ? 23 : 52, e = width==32 ? 127 : 1023;
    double normal = width==32 ? FLT_MIN : DBL_MIN;
    double largest = width==32 ? FLT_MAX : DBL_MAX;
    if (category==4 || category==5) {
        bool half = category==5;
        double shift = half ? .5 : 0.;
        double low = fmax(half ? 0. : 1.,ceil(a-shift));
        double high = fmin(half ? ldexp(1.,m)-1 : ldexp(1.,m+1),floor(b-shift));
        if (low>high) return NAN;
        u64 l=low,h=high;
        unsigned k=bit_length(l)+index_of(r,bit_length(h)-bit_length(l)+1);
        u64 end = UINT64_C(1)<<k;
        return between64(r,l>end/2 ? l : end/2,h<end ? h : end-1)+shift;
    }
    if (category==3 || category==14) {
        u64 l=magnitude_bits(a,width), h=magnitude_bits(fmin(b,largest),width);
        if (category==3) {
            u64 one=magnitude_bits(1.,width);
            u64 span=UINT64_C(1)<<(m-1-index_of(r,m));
            bool below = coin64(r);
            for (int i=0; i<2; i++,below=!below) {
                u64 x=below ? one-2*span+1 : one, y=below ? one-1 : one+span-1;
                if (x<l) x=l;
                if (y>h) y=h;
                if (x<=y) return magnitude_value(between64(r,x,y),width);
            }
        } else {
            u64 first=(l+(UINT64_C(1)<<m)-1)>>m, last=h>>m;
            if (!first) first=1;
            if (first<=last) {
                u64 base=between64(r,first,last)<<m;
                return magnitude_value(base-(coin64(r) && base>l),width);
            }
        }
        return NAN;
    }
    if (category==1) {
        a=fmax(a,normal);
        b=fmin(b,nextafter(.1,0.));
    } else if (category==2) {
        b=fmin(b,normal-(width==32 ? FLT_TRUE_MIN : DBL_TRUE_MIN));
    } else if (category==6) {
        a=fmax(a,ldexp(1.,e));
        b=fmin(b,largest);
    } else if (category==7 || category==8) {
        int k=category==7 ? (1+e)/2 : (1-e)/2;
        a=fmax(a,ldexp(1.,k-(category==7 ? 1 : 2)));
        b=fmin(b,nextafter(ldexp(1.,k+1),0.));
    }
    if (a>b) return NAN;
    u64 low=float_bits(a), high=float_bits(b);
    u64 base=between64(r,low>>52,high>>52)<<52;
    u64 last=base+((UINT64_C(1)<<52)-1);
    return from_word(between64(r,low>base ? low : base,high<last ? high : last));
}

static double signed_sample(stream *r, const float_field *f, int category) {
    bool neg=coin64(r);
    for (int i=0; i<2; i++,neg=!neg) {
        double a=fmax(f->width==32 ? FLT_TRUE_MIN : DBL_TRUE_MIN,neg ? -f->hi : f->lo);
        double b=fmin(DBL_MAX,neg ? -f->lo : f->hi);
        if (a>b) continue;
        double x=magnitude_sample(r,category,f->width,a,b);
        if (!isnan(x)) return neg ? -x : x;
    }
    return NAN;
}

static double sample_float(ah_case *tc, const float_field *f) {
    stream *r=&tc->rng;
    double u=unit(r), cumulative=0, x=NAN;
    int category=0;
    for (; category<16; category++) {
        cumulative+=tc->floats[category];
        if (u<cumulative) break;
    }
    if (category==0) {
        double pool[]={f->lo,f->hi,endpoint_next(f->lo,f->width),f->lo+1,
                       f->hi-1,-endpoint_next(-f->hi,f->width)};
        x=float_pick(r,f,pool,6);
    } else if (category==9) {
        if (isinf(f->lo) && isinf(f->hi)) {
            u64 sign = (u64)coin64(r)<<63;
            u64 payload = coin64(r) ? UINT64_C(1)<<51 : between64(r,1,(UINT64_C(1)<<52)-1);
            return from_word(sign | UINT64_C(0x7ff0000000000000) | payload);
        }
    } else if (category>=10 && category<=13) {
        double limits[]={INFINITY,f->width==32 ? FLT_MAX : DBL_MAX,
                         f->width==32 ? 0x1p24 : 0x1p53,0.};
        double v=limits[category-10], pool[]={v,-v};
        x=float_pick(r,f,pool,2);
    } else if (category==15) {
        bool decimal=coin64(r);
        u64 q=1;
        if (decimal) {
            unsigned digits=1+index_of(r,8);
            while (digits--) q*=10;
        } else q=2*between64(r,1,500)+1;
        u64 n=between64(r,1,decimal ? 100*q : 300);
        if (n%(decimal ? 5 : q)==0) n++;
        x=(double)n/q;
        if (coin64(r)) x=-x;
        if (float_valid(f,x)) return x;
        if (float_valid(f,-x)) return -x;
        if (isfinite(f->hi-f->lo)) {
            u64 d=2*between64(r,1,500)+1;
            x=f->lo+(f->hi-f->lo)*((double)between64(r,1,d-1)/d);
        }
    } else if (category<16) x=signed_sample(r,f,category);
    if (!isnan(x) && float_valid(f,x)) return x;
    if (coin64(r)) {
        x=signed_sample(r,f,16);
        if (!isnan(x)) return x;
    }
    u=unit(r);
    x=fmax(f->lo,-DBL_MAX)*(1-u)+fmin(f->hi,DBL_MAX)*u;
    return float_valid(f,x) ? x : simple_float(f);
}

static bool float_endpoint(double x, int width) {
    if (isnan(x)) return false;
    return isinf(x) || width==64 || (fabs(x)<=FLT_MAX && (float)x==x);
}

bool ah_draw_float(ah_case *tc, float_field *f) {
    if (tc->invalid || tc->used>=tc->limit || tc->used-tc->markers>=64 ||
        (f->width!=32 && f->width!=64) || f->lo==INFINITY || f->hi==-INFINITY ||
        !float_endpoint(f->lo,f->width) || !float_endpoint(f->hi,f->width) ||
        earlier(f->hi,f->lo)) {
        tc->invalid=true;
        return false;
    }
    tc->has_float=true;
    tc->float_width=f->width;
    choice *slot=&tc->tape[tc->used++];
    double x;
    if (tc->replay || tc->proposal) {
        x=from_word(slot->value);
        if (!slot->real || !float_valid(f,x)) {
            if (tc->replay) {
                tc->invalid=true;
                return false;
            }
            x=simple_float(f);
        }
    } else x=tc->simple ? simple_float(f) : sample_float(tc,f);
    f->raw=float_bits(x);
    *slot=(choice){.real=true,.value=f->raw,.lo=float_bits(f->lo),.hi=float_bits(f->hi)};
    f->value=f->width==32 && isfinite(x) ? narrow_real(f,x) : x;
    f->projected=float_bits(f->value);
    return true;
}

double ah_float(ah_case *tc, int width, double lo, double hi) {
    float_field f={.width=width,.lo=lo,.hi=hi};
    return ah_draw_float(tc,&f) ? f.value : lo;
}
