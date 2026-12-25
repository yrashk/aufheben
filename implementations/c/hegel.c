#include "internal.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <zlib.h>

/* Stream and sampler follow the portable implementation in ../ada.
   All shifts and state operations use unsigned arithmetic. */
typedef uint64_t u64;
typedef int64_t i64;
typedef struct { u64 s[4]; } stream;

typedef struct { bool flag; wide value, lo, hi; bool unsupported, real; } choice;
struct ah_case {
    stream rng;
    double weights[4], floats[17];
    bool simple, replay, proposal, invalid, rejected, product, has_float;
    int float_width;
    unsigned used, limit, list_end, markers, prefix;
    choice tape[129];
};

static stream start(u64 seed) {
    stream s;
    for (int i = 0; i < 4; i++) {
        u64 x = (seed += UINT64_C(0x9e3779b97f4a7c15));
        x = (x ^ (x >> 30)) * UINT64_C(0xbf58476d1ce4e5b9);
        x = (x ^ (x >> 27)) * UINT64_C(0x94d049bb133111eb);
        s.s[i] = x ^ (x >> 31);
    }
    return s;
}

static u64 rotate(u64 x, int n) { return (x << n) | (x >> (64 - n)); }

static u64 word(stream *rng) {
    u64 *s = rng->s;
    u64 result = s[0] + rotate(s[0] + s[3], 23);
    u64 t = s[1] << 17;
    s[2] ^= s[0];
    s[3] ^= s[1];
    s[1] ^= s[2];
    s[0] ^= s[3];
    s[2] ^= t;
    s[3] = rotate(s[3], 45);
    return result;
}

static double unit(stream *s) { return (word(s) >> 11) * 0x1p-53; }

static double shape(stream *s, double a) {
    if (a < 1) {
        double x = shape(s, a + 1);
        return x * pow(unit(s), 1 / a);
    }
    double d = a - 1.0 / 3, c = 1 / sqrt(9 * d);
    for (;;) {
        double x = sqrt(-2 * log(1 - unit(s)));
        x *= cos(6.283185307179586 * unit(s));
        double t = 1 + c * x;
        if (t <= 0) continue;
        double v = t * t * t, p = unit(s);
        if (p < 1 - .0331*x*x*x*x || log(p) < .5*x*x + d*(1 - v + log(v)))
            return d * v;
    }
}

static void spawn(ah_case *tc, stream *parent) {
    for (int i = 0; i < 4; i++) tc->rng.s[i] = word(parent);
    const double alpha[] = {.08, .8, .12, 2.2};
    double sum = 0;
    for (int i = 0; i < 4; i++) {
        tc->weights[i] = shape(&tc->rng, alpha[i]);
        sum += tc->weights[i];
    }
    for (int i = 0; i < 4; i++) tc->weights[i] /= sum;
    /* Floating point sampler parameters share this stream. */
    sum = 0;
    for (int i = 0; i < 17; i++) {
        tc->floats[i] = shape(&tc->rng, i == 16 ? 4 : (i >= 9 && i <= 13 ? .125 : .25));
        sum += tc->floats[i];
    }
    for (int i = 0; i < 17; i++) tc->floats[i] /= sum;
}

static unsigned index_of(stream *r, unsigned n) {
    u64 prod = (word(r) >> 32) * n;
    if ((uint32_t)prod > (UINT64_C(1) << 32) - n)
        prod += ((word(r) >> 32) * n) >> 32;
    return prod >> 32;
}

typedef struct {
    wide lo, hi, items[640];
    unsigned n;
} pool;

static void add(pool *p, wide v) {
    if (v < p->lo || v > p->hi) return;
    unsigned i = p->n;
    while (i && p->items[i-1] > v) i--;
    if (i && p->items[i-1] == v) return;
    memmove(p->items+i+1, p->items+i, (p->n-i)*sizeof(wide));
    p->items[i] = v;
    p->n++;
}

static void special(pool *p) {
    for (int j = -8; j <= 8; j++) add(p, j);
    for (int j = 4; j <= 13; j++) {
        wide v = (wide)1 << j;
        add(p, -v); add(p, 1-v); add(p, v-1); add(p, v);
    }
    add(p, INT16_MIN); add(p, INT16_MAX);
    add(p, INT32_MIN); add(p, INT32_MAX);
    add(p, INT64_MIN); add(p, INT64_MAX);
}

static void around(pool *p, wide v) {
    for (int i = -1; i <= 1; i++) {
        add(p, v+i);
        add(p, -v-i);
    }
}

static void diffuse(pool *p) {
    for (int j = 16; j <= 65; j++) around(p, (wide)1 << j);
    around(p, (wide)3258915847719004473 * 10);
    around(p, 510510); around(p, 6469693230); around(p, 304250263527210);
    wide fact = 1;
    for (int i = 1; i <= 20; i++) {
        fact *= i;
        if (i >= 9) around(p, fact);
    }
    for (wide v = 100000; v < INT64_MAX / 10; v *= 10) around(p, v);
    around(p, INT64_C(1000000000000000000));
    around(p, (wide)1000000000000000000 * 10);
}

/* SunPro range reduction and polynomial for positive inverse-CDF tails.
   Follow ../cpp/include/hegel/integers.h. See LICENSE.expm1. */
static double tail(double v) {
    static const double coeffs[] = {
        -2.0109921818362437e-7, 4.008217827329362e-6,
        -7.936507578674879e-5, 0.0015873015872548146,
        -0.03333333333333313, 1.0
    };
    int k = (int)nearbyint(v * 1.4426950408889634);
    double hi = v - k * 0.6931471803691238, lo = k * 1.9082149292705877e-10;
    double x = hi - lo, c = hi - x - lo, h = 0.5*x*x, poly = 0;
    for (unsigned i=0; i<sizeof coeffs/sizeof *coeffs; i++) poly = coeffs[i] + h*poly;
    double t = 3 - poly*0.5*x;
    double e = x * (h*((poly-t)/(6-x*t))-c) - c - h;
    double scale = ldexp(1.0,k);
    if (k > 56) return (x-e+1)*scale-1;
    if (k < 20) return (x-e+(1-1/scale))*scale;
    return (x-(e+1/scale)+1)*scale;
}

static double outer(double x) {
    double z = log2(1 + fabs(x)) / 13;
    return .5 + copysign(.5, x) * (z / sqrt(2 + z*z));
}

static double cdf(double x, double alpha, double beta, double edge) {
    if (x < -256) return alpha * outer(x);
    if (x <= 256) return edge + beta * ((x + 256) / 512);
    return edge + beta + alpha * (outer(x) - outer(256));
}

/* Multiply the two-word random input by the interval cardinality.
   If the discarded remainder is close to a carry, draw another product. */
static __uint128_t product(stream *s, __uint128_t n, __uint128_t *remainder) {
    // Low word first, as in the pinned u128 random draw. Form the four
    // 64-by-64 products without losing the carry through the middle limb.
    __uint128_t a = word(s);
    __uint128_t b = word(s);
    __uint128_t low = a * (u64)n, high = b * (n >> 64);
    __uint128_t cross1 = a * (n >> 64), cross2 = b * (u64)n;
    __uint128_t middle = (low >> 64) + (u64)cross1 + (u64)cross2;
    *remainder = (middle << 64) | (u64)low;
    return high + (cross1 >> 64) + (cross2 >> 64) + (middle >> 64);
}

static double quantile(stream *s, double lo, double hi, bool *uniform) {
    double z = log2(257) / 13;
    double density = .35355339059327423 * pow(1 + z*z/2, -1.5) / (13*257*log(2));
    double alpha = 1 / (512*density + (1 - (outer(256) - outer(-256))));
    double beta = alpha*density*512, edge = alpha*outer(-256);
    double a = cdf((double)lo - .5, alpha, beta, edge);
    double b = cdf((double)hi + .5, alpha, beta, edge);
    if (uniform && b - a < 1e-13) {
        *uniform = true;
        return 0;
    }
    double x = a + unit(s)*(b-a);
    double value;
    if (x > edge && x < edge + beta)
        value = -256 + 512*((x-edge)/beta);
    else {
        double q = x > edge ? outer(256)+(x-edge-beta)/alpha : x/alpha;
        double y = 13*((2*q-1)/sqrt(2*q*(1-q)));
        value = copysign(tail(fabs(y)*log(2)), y);
    }
    return round(value);
}

#if AH_BITS > 128
#include "big.inc"
#endif

static wide sample_int(ah_case *tc, wide lo, wide hi) {
    if (tc->simple || lo == hi) return lo > 0 ? lo : hi < 0 ? hi : 0;
    stream *s = &tc->rng;
    pool p = {.lo=lo, .hi=hi};
    double x = unit(s);
#if AH_BITS > 128
    wide edge = (wide)1 << 127;
    if (lo < -edge || hi >= edge) return big_sample(tc,lo,hi,x);
#endif
    __uint128_t width = (__uint128_t)hi - (__uint128_t)lo;
    if (width < 256) {
        add(&p, lo); add(&p, hi); special(&p); diffuse(&p);
        if (x < fmin(.5, .01*p.n)) return p.items[index_of(s, p.n)];
    } else {
        double cut = tc->weights[0];
        if (x < cut) {
            wide near[] = {lo, hi, lo + 1, hi - 1};
            return near[index_of(s, 4)];
        }
        for (int i = 1; i <= 2; i++) {
            cut += tc->weights[i];
            if (x < cut) {
                if (i == 1) special(&p); else diffuse(&p);
                if (p.n) return p.items[index_of(s, p.n)];
            }
        }
    }
    bool uniform = false;
    double value = quantile(s, (double)lo, (double)hi, &uniform);
    if (uniform) {
        __uint128_t rem, next;
        __uint128_t n = width + 1;
        __uint128_t top = product(s, n, &rem);
        if (rem > -(__uint128_t)n && product(s, n, &next) > ~rem) top++;
        return (__int128)((__uint128_t)lo + top);
    }
    if (value >= 0x1p127) return hi;
    if (value <= -0x1p127) return lo;
    return (wide)value < lo ? lo : (wide)value > hi ? hi : (wide)value;
}

#include "float_sample.inc"

static wide draw(ah_case *tc, bool flag, wide lo, wide hi, double p) {
    bool forced = flag && (p == 0 || p == 1);
    if (tc->invalid || lo > hi || !(p >= 0 && p <= 1) || tc->used - tc->markers >= 64 ||
        (tc->used >= tc->limit && !(tc->replay && forced))) {
        tc->invalid = true;
        return flag ? 0 : lo;
    }
    choice *item = &tc->tape[tc->used++];
    wide v;
    if (tc->replay && forced) {
        // Still advance one slot. A later ordinary draw cannot reuse it.
        v = p == 1;
    } else if (tc->replay) {
        v = item->value;
        if (item->unsupported || item->real || item->flag != flag || v < lo || v > hi) {
            tc->invalid = true;
            return flag ? 0 : lo;
        }
    } else if (tc->product && tc->proposal) {
        v = item->value;
        if (flag) {
            if (p == 0 || p == 1) v = p == 1;
        } else if (v < lo || v > hi) {
            // A copied interior choice takes the destination's unit.
            v = lo > 0 ? lo : hi < 0 ? hi : 0;
            if (v < hi) v++;
            else if (v > lo) v--;
        }
    } else if (tc->proposal && tc->used <= tc->prefix && !flag && !item->flag) {
        // A copied endpoint may narrow the next interval. Repair only
        // proposals. A saved recording must still fit the actual bounds.
        v = item->value;
        if (v < lo || v > hi) v = lo > 0 ? lo : hi < 0 ? hi : 0;
    } else if (flag) {
        v = p == 1 || (p > 0 && !tc->simple && word(&tc->rng) < (u64)(p * 0x1p64));
    } else {
        v = sample_int(tc, lo, hi);
    }
    *item = (choice){flag, v, lo, hi, false, false};
    return v;
}

i64 ah_int(ah_case *tc, i64 lo, i64 hi) {
    return draw(tc, false, lo, hi, 0);
}

u64 ah_uint(ah_case *tc, u64 lo, u64 hi) {
    return draw(tc, false, lo, hi, 0);
}

#if AH_BITS > 128
#if AH_BITS == 1088
ah_i1088 ah_int1088(ah_case *tc, ah_i1088 lo, ah_i1088 hi) {
    return draw(tc, false, lo, hi, 0);
}
#endif
ah_i192 ah_int192(ah_case *tc, ah_i192 lo, ah_i192 hi) {
    return draw(tc, false, lo, hi, 0);
}
#endif

__int128 ah_int128(ah_case *tc, __int128 lo, __int128 hi) {
    return draw(tc, false, lo, hi, 0);
}

bool ah_bool(ah_case *tc, double p) {
    return draw(tc, true, p == 1, p != 0, p);
}

#include "list.inc"
#include "product.inc"

/* V1 recordings with a raw or zlib envelope. */
static const char digits[] =
    "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

#include "short_deflate.inc"

static void envelope(unsigned char *data, unsigned n, char *out) {
    if (n > 12) {
        unsigned size = pack(data+1, n-1);
        if (size < n-1) { data[0] = 1; n = size+1; }
    }
    for (unsigned i = 0; i < n; i += 3) {
        unsigned v = data[i] << 16;
        if (i+1 < n) v |= data[i+1] << 8;
        if (i+2 < n) v |= data[i+2];
        *out++ = digits[v >> 18];
        *out++ = digits[v >> 12 & 63];
        *out++ = i+1 < n ? digits[v >> 6 & 63] : '=';
        *out++ = i+2 < n ? digits[v & 63] : '=';
    }
    *out = 0;
}

static void encode(const ah_case *tc, char *out) {
    unsigned char data[AH_TAPE_BYTES] = {0, tc->used};
    unsigned n = 5;
    for (unsigned i = 0; i < tc->used; i++) {
        choice c = tc->tape[i];
        if (c.real) {
            data[n++] = 2;
            for (unsigned j=0; j<8; j++) data[n++] = (uint64_t)c.value >> (8*j);
            continue;
        }
        data[n++] = c.flag;
        if (c.flag) {
            data[n++] = c.value;
        } else {
            data[n++] = 10;
            unsigned pos = n;
            n += 4;
            uwide bits = c.value;
            for (int j = 0; j < AH_BITS/8; j++, bits >>= 8) data[n++] = bits;
            while (n > pos + 5 &&
                   ((data[n-1] == 0 && data[n-2] < 128) ||
                    (data[n-1] == 255 && data[n-2] >= 128))) data[--n] = 0;
            data[pos] = n - pos - 4;
        }
    }
    envelope(data,n,out);
}

typedef struct {
    ah_decimal *values;
    unsigned count, used;
    unsigned char data[AH_TAPE_BYTES];
} prefix;

/* Re-encode legacy and sign-extended inputs as minimal signed bytes.
   Accumulate the magnitude in base ten, complementing negative input
   and adding one after the last byte. */
static bool append_integer(prefix *p, unsigned index, const unsigned char *src,
                           unsigned size, bool neg) {
    unsigned fill = neg ? 255 : 0;
    while (size && src[size-1] == fill) size--;
    bool extend = !size || (src[size-1] >= 128) != neg;
    unsigned length = size + extend;
    if (p->used + 6 + length > sizeof p->data) return false;
    unsigned char *dst = p->data + p->used;
    dst[0] = 0;
    dst[1] = 10;
    for (unsigned i=0; i<4; i++) dst[2+i] = length >> (8*i);
    memcpy(dst+6,src,size);
    if (extend) dst[6+size] = fill;
    p->used += 6 + length;

    char *s = p->values[index];
    if (neg) *s++ = '-';
    unsigned n = 1;
    s[0] = '0';
    for (unsigned i=size; i || neg; i--) {
        unsigned carry = i ? src[i-1] ^ fill : 1;
        for (unsigned j=0; j<n; j++) {
            carry += (s[j]-'0') * (i ? 256 : 1);
            s[j] = '0' + carry%10;
            carry /= 10;
        }
        while (carry) {
            s[n++] = '0' + carry%10;
            carry /= 10;
        }
        if (!i) break;
    }
    for (unsigned j=0; j<n/2; j++) {
        char d = s[j];
        s[j] = s[n-j-1];
        s[n-j-1] = d;
    }
    s[n] = 0;
    return true;
}

typedef struct { const unsigned char *data; unsigned left; } reader;

static bool length(reader *r, unsigned *out) {
    if (r->left < 4) return false;
    const unsigned char *p = r->data;
    *out = p[0] | (unsigned)p[1]<<8 | (unsigned)p[2]<<16 | (unsigned)p[3]<<24;
    r->data += 4;
    r->left -= 4;
    return true;
}

// Validate every declared choice. Unsupported values can remain unread,
// but cannot satisfy either kind of draw.
static bool read_list(reader *r, ah_case *tc, unsigned depth, prefix *save) {
    unsigned count;
    if (depth > 100 || !length(r, &count)) return false;
    if (!depth) {
        if (count > 129) return false;
        if (save && count < save->count) return false;
        if (tc) tc->limit = count;
    }
    for (unsigned i = 0; i < count; i++) {
        if (!r->left) return false;
        unsigned tag = *r->data++, size = 0;
        r->left--;
        bool capture = !depth && save && i < save->count;
        if (capture && tag != 0) return false;
        choice item = {.unsupported=true};
        if (tag == 0) {
            if (!r->left) return false;
            unsigned code = *r->data++;
            r->left--;
            if (code > 10) return false;
            if (code == 10) {
                if (!length(r, &size)) return false;
            } else size = 1u << (code % 5);
            if (size > r->left) return false;
            bool negative = (code < 5 || code == 10) && size && r->data[size-1] >= 128;
            if (capture && !append_integer(save,i,r->data,size,negative)) return false;
            uwide value = negative ? ~(uwide)0 : 0;
            bool fits = true;
            for (unsigned j = size; j; j--) {
                if (j > AH_BITS/8 && r->data[j-1] != (negative ? 255 : 0)) fits = false;
                value = (value << 8) | r->data[j-1];
            }
            if (fits && (value >> (AH_BITS-1)) == negative) item = (choice){.value=(wide)value};
        } else if (tag == 1) {
            if (!r->left) return false;
            item = (choice){.flag=true, .value=*r->data != 0};
            size = 1;
        } else if (tag == 2) {
            size = 8;
            if (r->left < size) return false;
            uint64_t bits = 0;
            for (unsigned j=0; j<8; j++) bits |= (uint64_t)r->data[j] << (8*j);
            item = (choice){.real=true, .value=bits};
        } else if (tag == 3 || tag == 4) {
            if (!length(r, &size)) return false;
            if (tag == 4) {
                if (size > r->left / 4) return false;
                size *= 4;
            }
        } else if (tag == 5) {
            if (!read_list(r, tc, depth + 1, save)) return false;
        } else return false;
        if (size > r->left) return false;
        r->data += size;
        r->left -= size;
        if (!depth && tc) tc->tape[i] = item;
    }
    return true;
}

static bool decode(ah_case *tc, const char *blob, prefix *save) {
    if (!blob) return false;
    unsigned char raw[AH_TAPE_BYTES], plain[AH_TAPE_BYTES-1];
    size_t len = strlen(blob);
    if (len < 4 || len % 4 || len > 4*(AH_TAPE_BYTES/3)) return false;
    unsigned n = 0, bits = 0, buf = 0;
    size_t pad = (blob[len-1] == '=') + (blob[len-2] == '=');
    for (size_t i = 0; i < len - pad; i++) {
        const char *d = strchr(digits, blob[i]);
        if (!d) return false;
        buf = (buf << 6) | (unsigned)(d-digits);
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            raw[n++] = buf >> bits;
        }
    }
    if ((buf & ((1u << bits)-1)) || raw[0] > 1) return false;
    unsigned char *data = raw + 1;
    n--;
    if (raw[0]) {
        uLongf size = sizeof plain;
        // Only the first zlib stream belongs to this V1 envelope.
        if (uncompress(plain, &size, data, n) != Z_OK)
            return false;
        n = size;
        data = plain;
    }
    reader records = {data, n};
    return read_list(&records, tc, 0, save);
}

bool ah_integer_prefix(const char *blob, ah_decimal *values, unsigned count, ah_result *out) {
    if (!count || count > 129) return false;
    prefix p = {.values=values, .count=count, .used=5, .data={0,count}};
    if (!decode(NULL,blob,&p)) return false;
    envelope(p.data,p.used,out->blob);
    return true;
}

ah_result ah_replay(ah_property property, void *ctx, const char *blob) {
    ah_case tc = {.replay=true};
    ah_result result = {.status=AH_INVALID};
    if (!property || !decode(&tc, blob, NULL)) return result;
    bool pass = property(&tc, ctx);
    result.cases = 1;
    if (!tc.invalid) {
        if (tc.rejected) {
            result.status = AH_REJECT;
            result.rejected = 1;
            encode(&tc, result.blob);
            return result;
        }
        result.status = pass ? AH_PASS : AH_FAIL;
        encode(&tc, result.blob);
    }
    return result;
}

/* Coordinate reduction reruns the property with current bounds. A shorter
   prefix is kept only if the callback completes and still fails. */
static bool try_value(ah_case *best, unsigned i, wide x, ah_property fn, void *ctx) {
    ah_case trial = *best;
    trial.replay = true;
    trial.limit = best->used;
    trial.used = trial.markers = 0;
    trial.tape[i].value = x;
    if (fn(&trial, ctx) || trial.invalid || trial.rejected) return false;
    *best = trial;
    return true;
}

static void reduce(ah_case *best, ah_property fn, void *ctx) {
    for (unsigned i = 0; i < best->used; i++) {
        choice c = best->tape[i];
        wide target = c.lo > 0 ? c.lo : c.hi < 0 ? c.hi : 0;
        if (target == c.value || try_value(best, i, target, fn, ctx)) continue;
        wide bad = c.value, good = target;
        while (true) {
            wide mid = good/2 + bad/2 + (good%2 + bad%2)/2;
            if (mid == good || mid == bad) break;
            if (try_value(best, i, mid, fn, ctx)) bad = mid;
            else good = mid;
        }
    }
}

ah_result ah_check(ah_property property, void *ctx, u64 seed, unsigned cases) {
    return ah_check_filtered(property, ctx, seed, cases, false);
}

bool ah_reject(ah_case *tc) {
    tc->rejected = true;
    return true;
}

ah_result ah_check_filtered(ah_property property, void *ctx, u64 seed,
                            unsigned cases, bool suppress_filter) {
    return ah_check_traced(property, ctx, seed, cases, suppress_filter, NULL);
}

#include "scalar.inc"
#include "float_shrink.inc"
#include "pair.inc"

static ah_result check(cache *seen, const groups *layout, ah_property property, void *ctx, u64 seed,
                          unsigned cases, bool suppress_filter, ah_observer observe) {
    ah_result result = {.status=AH_INVALID};
    if (!property || !cases) return result;
    stream parent = start(seed);
    u64 valid = 0;
    unsigned attempts = 0;
    ah_case base = {0};
    while (valid < cases) {
        ah_case tc = {.simple=!result.cases && cases > 1, .limit=129};
        if (attempts) {
            attempts--;
            tc = base;
            if (layout) {
                if (!copy_span(layout, &tc, &parent, seen)) continue;
            } else if (!copy_element(&tc, &parent, seen)) continue;
        }
        if (!tc.simple) spawn(&tc, &parent);
        bool pass = property(&tc, ctx);
        result.cases++;
        if (tc.invalid) return result;
        bool can_copy = layout ? layout->count > 0 : copyable(&tc);
        if (cases > 10 && can_copy && !known(&tc, *bucket(seen, &tc))) {
            history *entry = malloc(sizeof(*entry) + tc.used * sizeof(wide));
            if (!entry) return result;
            history **head = bucket(seen, &tc);
            entry->next = *head;
            entry->n = tc.used;
            for (unsigned i=0; i<tc.used; i++) entry->values[i] = tc.tape[i].value;
            *head = entry;
        }
        if (observe) observe(ctx, "generate", tc.rejected ? AH_REJECT : pass ? AH_PASS : AH_FAIL, false);
        if (tc.rejected) {
            result.rejected++;
            if (!suppress_filter && valid < 10 && result.rejected >= 50) {
                result.status = AH_FILTER_TOO_MUCH;
                return result;
            }
            if (result.rejected > 458 + 100 * valid) {
                result.status = valid ? AH_PASS : AH_UNSATISFIABLE;
                return result;
            }
            continue;
        }
        valid++;
        if (pass && !tc.used) break;
        if (pass && !tc.proposal && can_copy && valid >= 10) {
            base = tc;
            attempts = 5;
        }
        if (!pass) {
            // The rank reducer requires headroom for signed distances.
            if (tc.has_float) {
                if (tc.used==1 && tc.tape[0].real && !reduce_float(&tc,property,ctx,observe)) return result;
            } else if (tc.used == 1 && !tc.tape[0].flag &&
                ah_rankable(tc.tape[0].lo, tc.tape[0].hi)) {
                if (!reduce_scalar(&tc, property, ctx, observe)) return result;
            } else if (tc.used == 2 && tc.list_end == 2 && !tc.markers &&
                       tc.tape[0].lo <= 0 && tc.tape[0].hi >= 0 &&
                       tc.tape[0].lo == tc.tape[1].lo && tc.tape[0].hi == tc.tape[1].hi) {
                if (!reduce_pair(&tc,property,ctx,observe)) return result;
            } else {
                reduce(&tc, property, ctx);
            }
            encode(&tc, result.blob);
            ah_result confirmed = ah_replay(property, ctx, result.blob);
            if (observe) observe(ctx, "final", confirmed.status, false);
            confirmed.cases = result.cases;
            confirmed.rejected = result.rejected;
            if (confirmed.status != AH_FAIL) confirmed.status = AH_INVALID;
            return confirmed;
        }
    }
    result.status = AH_PASS;
    return result;
}

static ah_result run(const groups *layout, ah_property property, void *ctx, u64 seed,
                          unsigned cases, bool suppress_filter, ah_observer observe) {
    cache seen = {0};
    ah_result result = check(&seen, layout, property, ctx, seed, cases, suppress_filter, observe);
    for (unsigned i=0; i<BUCKETS; i++) {
        history *entry = seen.bucket[i];
        while (entry) {
            history *next = entry->next;
            free(entry);
            entry = next;
        }
    }
    return result;
}

ah_result ah_check_traced(ah_property property, void *ctx, u64 seed,
                          unsigned cases, bool suppress_filter, ah_observer observe) {
    return run(NULL, property, ctx, seed, cases, suppress_filter, observe);
}

ah_result ah_check_product(const ah_product *plan, ah_property property, void *ctx,
                           u64 seed, unsigned cases, ah_observer observe) {
    groups layout = {.plan=plan};
    if (cases > 10) group_spans(&layout);
    return run(&layout, property, ctx, seed, cases, false, observe);
}
