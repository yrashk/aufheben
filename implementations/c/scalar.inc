/* Single integer reduction. Pass order and search follow the independent
   Aufheben model in ../python/hegel/shrink.py. Use wide intermediates for
   distances to INT64_MIN and interleaved positive/negative ranks. */
typedef __int128 distance;
typedef struct { wide x; bool failed; } outcome;
typedef struct scalar {
    bool (*component)(struct scalar *, distance, bool);
    ah_case *tc;
    ah_property fn;
    void *ctx;
    ah_observer observe;
    distance best, lo, hi;
    wide origin;
    bool reflected, coarse, invalid;
    unsigned adopted;
    outcome *seen;
    size_t used, cap;
} scalar;

static distance magnitude(distance x) { return x < 0 ? -x : x; }
static distance rank_of(distance x) { return 2*magnitude(x) - (x > 0); }
static int width_of(distance x) {
    int n = 0;
    while (x) { x >>= 1; n++; }
    return n;
}

static enum ah_status invoke(scalar *s, wide x) {
    ah_case trial = {.replay=true, .limit=1};
    trial.tape[0].value = x;
    bool pass = s->fn(&trial, s->ctx);
    if (trial.invalid || trial.used != 1) return AH_INVALID;
    return trial.rejected ? AH_REJECT : pass ? AH_PASS : AH_FAIL;
}

enum mode { REDUCE, INSPECT, PROBE };
static bool candidate(scalar *s, distance v, enum mode mode) {
    if (v == s->best) return true;
    if (s->invalid || v < s->lo || v > s->hi || s->adopted >= 500) return false;
    bool better = rank_of(v) < rank_of(s->best);
    if (!better && mode == REDUCE) return false;
    wide x = (s->origin + (s->reflected ? -v : v));
    size_t i = 0;
    while (i < s->used && s->seen[i].x != x) i++;
    bool fresh = i == s->used;
    enum ah_status status = AH_PASS;
    if (fresh) {
        if (i == s->cap) {
            size_t cap = s->cap * 2;
            outcome *larger = realloc(s->seen, cap * sizeof(outcome));
            if (!larger) { s->invalid = true; return false; }
            s->seen = larger;
            s->cap = cap;
        }
        status = invoke(s, x);
        s->seen[s->used++] = (outcome){x, status == AH_FAIL};
    }
    bool accept = better && mode != INSPECT && s->seen[i].failed;
    // A small nonnegative branch can inspect zero before adopting it.
    if (fresh && s->observe)
        s->observe(s->ctx, "shrink", status, accept && !(s->coarse && !v));
    if (accept) {
        s->best = v;
        s->tc->tape[0].value = x;
        s->adopted++;
    }
    return accept;
}

static bool lower(scalar *s, distance v) {
    if (s->component) return s->component(s,v,false);
    return candidate(s, v, REDUCE) || (v && candidate(s, -v, REDUCE));
}

enum search_kind { LOW_BITS, SHIFT, STEP_TWO, STEP_ONE };
static bool try_step(scalar *s, enum search_kind kind, distance base, distance k) {
    if (kind == LOW_BITS) {
        int bits = width_of(base);
        return k < bits && lower(s, base % ((distance)1 << (bits-k)));
    }
    if (kind == SHIFT) return lower(s, k >= 64 ? 0 : base >> k);
    distance delta = kind == STEP_TWO ? k*2 : k;
    return base >= delta && lower(s, base-delta);
}

static void search_steps(scalar *s, enum search_kind kind) {
    distance base = magnitude(s->best), k = 1;
    while (try_step(s, kind, base, k)) k = k < 5 ? k+1 : k*2;
    if (k <= 5) return;
    distance lo = k/2, hi = k;
    while (hi-lo > 1) {
        distance mid = (lo+hi)/2;
        if (try_step(s, kind, base, mid)) lo = mid;
        else hi = mid;
    }
}

static void minimize(scalar *s) {
    lower(s, 0);
    lower(s, 1);
    search_steps(s, LOW_BITS);
    distance base = magnitude(s->best);
    if (base > 255) {
        lower(s, base >> (width_of(base)-8));
        lower(s, base & 255);
    }
    while (s->best) {
        distance previous = magnitude(s->best);
        search_steps(s, SHIFT);
        const int divisors[] = {3, 5, 7, 10};
        for (int i = 0; i < 4; i++)
            if (magnitude(s->best) >= divisors[i]) lower(s, magnitude(s->best)/divisors[i]);
        distance n = magnitude(s->best);
        for (int d = 2; d <= 1000 && d*d <= n; d++) {
            if (n % d) continue;
            if (d > 7) lower(s, magnitude(s->best)/d);
            do n /= d; while (n % d == 0);
        }
        if (n > 7) lower(s, magnitude(s->best)/n);
        for (int radix = 10; radix >= 2; radix -= 8) {
            n = magnitude(s->best);
            for (distance power = radix; power < n && n % power == 0; power *= radix) {
                if (n % (power * radix)) { lower(s, power); break; }
            }
        }
        search_steps(s, STEP_TWO);
        search_steps(s, STEP_ONE);
        if (previous == magnitude(s->best)) break;
    }
    distance x = magnitude(s->best);
    int bits = width_of(x), step = 1;
    for (int keep = 2; bits > 8 && keep < bits; keep += step) {
        distance prefix = x >> (bits-keep);
        if (s->component ? s->component(s,prefix,true) :
            candidate(s, s->best < 0 ? -prefix : prefix, REDUCE)) break;
        if (keep >= 8 && !(keep & (keep-1))) step = keep/2;
    }
}

/* A bounded interval alternates signs until only the longer tail remains. */
static distance integer_index(distance lo, distance hi, distance x) {
    distance paired = -lo < hi ? -lo : hi;
    return magnitude(x) <= paired ? rank_of(x) : magnitude(x)+paired;
}

static distance integer_at(distance lo, distance hi, distance pos) {
    distance paired = -lo < hi ? -lo : hi;
    if (pos <= 2*paired) return pos%2 ? (pos+1)/2 : -pos/2;
    return hi > -lo ? pos-paired : paired-pos;
}

static void neighbor(scalar *s, distance x, int delta) {
    distance pos = integer_index(s->lo,s->hi,x) + delta;
    if (pos < 0 || pos > s->hi-s->lo) return;
    candidate(s, integer_at(s->lo,s->hi,pos), PROBE);
}

static void scalar_pass(scalar *s, int pass) {
    distance old;
    switch (pass) {
    case 0: candidate(s, 0, REDUCE); break;
    case 1: if (s->best < 0) candidate(s, -s->best, REDUCE); break;
    case 2:
        do { old = s->best; minimize(s); } while (s->best != old);
        break;
    case 3:
    case 4:
        do {
            old = s->best;
            distance a = 0, b = s->reflected ? 0 : old;
            while (b-a > 1) {
                distance mid = (a+b)/2;
                if (candidate(s, mid, REDUCE)) b = mid;
                else a = mid;
            }
        } while (old != s->best);
        if (pass == 4 && s->best)
            candidate(s, s->best + (s->best < 0 ? 1 : -1), INSPECT);
        break;
    case 5:
        neighbor(s, s->best, 1);
        candidate(s, -s->lo >= s->hi ? s->lo : s->hi, PROBE);
        break;
    case 6:
        old = s->best;
        for (int d = 1; d <= 5; d++) {
            neighbor(s, old, d);
            neighbor(s, old, -d);
        }
    }
}

static bool reduce_scalar(ah_case *tc, ah_property fn, void *ctx, ah_observer observe) {
    choice c = tc->tape[0];
    scalar s = {.tc=tc, .fn=fn, .ctx=ctx, .observe=observe, .reflected=c.hi<0,
                .coarse=c.lo==0 && c.value<=10, .cap=64, .used=1};
    s.origin = s.reflected ? c.hi : c.lo > 0 ? c.lo : 0;
    s.best = s.reflected ? s.origin-c.value : c.value-s.origin;
    s.lo = s.reflected ? 0 : c.lo-s.origin;
    s.hi = s.reflected ? s.origin-c.lo : c.hi-s.origin;
    for (int i = 0; i < 5; i++) {
        enum ah_status status = invoke(&s, c.value);
        if (observe) observe(ctx, "unreported", status, false);
        if (status != AH_FAIL) return false;
    }
    s.seen = malloc(s.cap * sizeof(outcome));
    if (!s.seen) return false;
    s.seen[0] = (outcome){c.value, true};
    int order[] = {0,1,2,3,4,5,6};
    while (!s.invalid) {
        int improved[7], idle[7], n = 0, m = 0;
        for (int i = 0; i < 7; i++) {
            distance old = s.best;
            scalar_pass(&s, order[i]);
            if (old == s.best) idle[m++] = order[i];
            else improved[n++] = order[i];
        }
        if (!n) break;
        memcpy(order, improved, n*sizeof(int));
        memcpy(order+n, idle, m*sizeof(int));
    }
    free(s.seen);
    return !s.invalid;
}
