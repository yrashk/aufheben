/* V1 records the binary64 choice before any binary32 projection. */
#include <math.h>
#include <float.h>

_Static_assert(sizeof(double)==8 && DBL_MANT_DIG==53 && FLT_MANT_DIG==24,
               "tuple replay requires binary64 and binary32");

typedef struct {
    int width;
    double lo, hi, value;
    uint64_t raw, projected;
} float_field;

static uint64_t float_bits(double x) {
    uint64_t bits;
    memcpy(&bits,&x,sizeof bits);
    return bits;
}

/* Generator bounds distinguish the two zeros. Tuple predicates tie them. */
static bool earlier(double x, double y) {
    return x < y || (x == y && signbit(x) && !signbit(y));
}

static bool compile_float(float_field *f, json *obj, int fields) {
    json *w = json_object_object_get(obj,"width");
    if (!json_object_is_type(w,json_type_int)) return false;
    f->width = json_object_get_int(w);
    if (f->width!=32 && f->width!=64) return false;
    f->lo = -INFINITY;
    f->hi = INFINITY;
    for (unsigned i=0; i<2; i++) {
        json *bound;
        if (!json_object_object_get_ex(obj,i ? "hi" : "lo",&bound)) continue;
        fields--;
        if (!json_object_is_type(bound,json_type_double) &&
            !json_object_is_type(bound,json_type_int)) return false;
        double x = json_object_get_double(bound);
        if (!isfinite(x) || (f->width==32 && (fabs(x)>FLT_MAX || (float)x!=x))) return false;
        json *open;
        if (json_object_object_get_ex(obj,i ? "hi_open" : "lo_open",&open)) {
            fields--;
            if (!json_object_is_type(open,json_type_boolean)) return false;
            if (json_object_get_boolean(open)) {
                double direction = i ? -INFINITY : INFINITY;
                x = f->width==32 ? nextafterf((float)x,direction) : nextafter(x,direction);
                if (!isfinite(x)) return false;
            }
        }
        if (i) f->hi = x;
        else f->lo = x;
    }
    return fields==2 && !earlier(f->hi,f->lo);
}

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

static bool replay_real(ah_case *tc, float_field *f) {
    if (!ah_replay_float(tc,&f->raw)) return false;
    double x;
    memcpy(&x,&f->raw,sizeof x);
    if (earlier(x,f->lo) || earlier(f->hi,x) ||
        (f->width==32 && x!=0 && fabs(x)<FLT_TRUE_MIN) ||
        (isnan(x) && (isfinite(f->lo) || isfinite(f->hi)))) return false;
    f->projected = f->raw;
    if (f->width==32 && isfinite(x)) {
        x = narrow_real(f,x);
        f->projected = float_bits(x);
    }
    f->value = x;
    return true;
}

static void float_wire(uint64_t bits) {
    double x;
    memcpy(&x,&bits,sizeof x);
    if (isfinite(x) && !(x==0 && signbit(x))) printf("%.17e",x);
    else {
        printf("[\"float\",");
        integer(bits);
        putchar(']');
    }
}

static void float_node(const float_field *f) {
    double normal = f->width==32 ? FLT_MIN : DBL_MIN;
    double tiny = f->width==32 ? FLT_TRUE_MIN : DBL_TRUE_MIN;
    printf("{\"type\":\"float\",\"was_forced\":false,\"value\":");
    float_wire(f->raw);
    printf(",\"constraints\":{\"min_value\":");
    float_wire(float_bits(f->lo));
    printf(",\"max_value\":");
    float_wire(float_bits(f->hi));
    printf(",\"allow_nan\":%s,\"allow_infinity\":%s,\"smallest_nonzero_magnitude\":%.17e}}",
           flag(isinf(f->lo) && isinf(f->hi)),flag(isinf(f->lo) || isinf(f->hi)),
           f->lo < normal && f->hi > -normal ? tiny : normal);
}

/* Never round an integer to compare it to a float. Split off the
   fractional remainder after ruling out overflow on narrower builds. */
static int real_order(double x, wide y) {
    if (isinf(x)) return x<0 ? -1 : 1;
#if AH_BITS < 1024
    double limit = ldexp(1.,AH_BITS-1);
    if (x >= limit) return 1;
    if (x < -limit) return -1;
#endif
    double whole;
    double fraction = modf(x,&whole);
    wide n = (wide)whole;
    if (n != y) return n > y ? 1 : -1;
    return (fraction>0) - (fraction<0);
}
