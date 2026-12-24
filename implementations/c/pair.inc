/* Fixed-length integer pairs containing zero. Follow the Java and Lua
   schedule, including probes that can be adopted later from the cache. */
typedef struct { distance x[2]; bool failed; } pair_entry;
typedef struct {
    ah_property fn;
    ah_observer observe;
    void *ctx;
    distance best[2], checkpoint[2], lo, hi;
    pair_entry *seen;
    size_t used, capacity;
    unsigned changed, adopted, coordinate;
    bool invalid;
} pair_state;

static enum ah_status pair_invoke(pair_state *s, distance left, distance right, unsigned n) {
    ah_case trial = {.replay=true, .limit=n};
    trial.tape[0].value = left;
    trial.tape[1].value = right;
    bool pass = s->fn(&trial, s->ctx);
    if (trial.used != n || trial.invalid != (n == 1)) s->invalid = true;
    if (n == 1 || s->invalid) return AH_INVALID;
    if (trial.list_end != 2) s->invalid = true;
    return trial.rejected ? AH_REJECT : pass ? AH_PASS : AH_FAIL;
}

static bool pair_attempt(pair_state *s, distance a, distance b, enum mode mode) {
    if (s->invalid || s->adopted >= 500 || a < s->lo || b < s->lo || a > s->hi || b > s->hi)
        return false;
    bool better = rank_of(a) < rank_of(s->best[0]) ||
                  (a == s->best[0] && rank_of(b) < rank_of(s->best[1]));
    if (!better && mode == REDUCE) return false;
    bool eligible = better && mode != INSPECT;
    size_t i = 0;
    while (i < s->used && (s->seen[i].x[0] != a || s->seen[i].x[1] != b)) i++;
    if (i == s->used) {
        if (i == s->capacity) {
            size_t cap = s->capacity*2;
            pair_entry *larger = realloc(s->seen, cap*sizeof(*larger));
            if (!larger) { s->invalid = true; return false; }
            s->capacity = cap;
            s->seen = larger;
        }
        enum ah_status status = pair_invoke(s,a,b,2);
        s->seen[s->used++] = (pair_entry){{a,b}, status == AH_FAIL};
        if (s->observe) s->observe(s->ctx,"shrink",status,eligible && status == AH_FAIL);
    }
    if (!eligible || !s->seen[i].failed) return false;
    s->best[0] = a;
    s->best[1] = b;
    s->adopted++;
    for (int j=0; j<2; j++)
        if (s->best[j] != s->checkpoint[j]) s->changed |= 1u << j;
    return true;
}

static bool pair_replace(pair_state *s, int i, distance value, enum mode mode) {
    if (s->best[i] == value) return true;
    return i ? pair_attempt(s,s->best[0],value,mode) : pair_attempt(s,value,s->best[1],mode);
}

enum pair_move { HALVE_BOTH, SUBTRACT_TWO, SUBTRACT_ONE, OFFSET_BOTH, REFLECT_BOTH, TOGETHER };

static bool pair_move(pair_state *s, enum pair_move move, distance a, distance b, distance k) {
    int sign = a < 0 ? -1 : 1;
    if (move == TOGETHER)
        return k <= magnitude(a) && pair_attempt(s,a-sign*k,b-sign*k,REDUCE);
    if (move == OFFSET_BOTH || move == REFLECT_BOTH) {
        if (k > magnitude(a) || k > magnitude(b)) return false;
        int flip = move == OFFSET_BOTH ? 1 : -1;
        return pair_attempt(s,flip*(a-sign*k),flip*(b+(b<0 ? k : -k)),REDUCE);
    }
    distance value = move == HALVE_BOTH ? (k >= 64 ? 0 : sign*(magnitude(a) >> k))
        : s->best[0] - sign*(move == SUBTRACT_TWO ? 2*k : k);
    return pair_attempt(s,value,value,REDUCE);
}

static void pair_search(pair_state *s, enum pair_move move, distance a, distance b) {
    distance k = 1;
    while (pair_move(s,move,a,b,k)) k = k < 5 ? k+1 : 2*k;
    if (k <= 5) return;
    distance lo = k/2, hi = k;
    while (hi-lo > 1) {
        distance mid = (lo+hi)/2;
        if (pair_move(s,move,a,b,mid)) lo = mid;
        else hi = mid;
    }
}

static void pair_offset(pair_state *s) {
    if (s->changed != 3 || !s->best[0] || !s->best[1]) return;
    distance a = s->best[0], b = s->best[1];
    pair_search(s,OFFSET_BOTH,a,b);
    if (s->lo < 0) pair_search(s,REFLECT_BOTH,a,b);
    s->changed = 0;
    memcpy(s->checkpoint,s->best,sizeof(s->best));
}

/* The scalar passes choose distances. The pair owns the complete
   recording, cache, observer and any coupled change to the other side. */
static bool pair_lower(scalar *coordinate, distance value, bool prefix) {
    pair_state *s = coordinate->ctx;
    if (prefix && coordinate->best < 0) value = -value;
    bool ok = pair_replace(s,s->coordinate,value,REDUCE);
    if (!ok && !prefix && value > 0) ok = pair_replace(s,s->coordinate,-value,REDUCE);
    if (ok && !prefix) pair_offset(s);
    coordinate->best = s->best[s->coordinate];
    return ok;
}

static void pair_balance(pair_state *s) {
    distance total = s->best[0]+s->best[1];
    distance lo = 0, hi = magnitude(s->best[0]);
    int sign = s->best[0] < 0 ? -1 : 1;
    if (pair_attempt(s,0,total,REDUCE)) return;
    while (hi-lo > 1) {
        distance mid = (lo+hi)/2;
        if (pair_attempt(s,sign*mid,total-sign*mid,REDUCE)) hi = mid;
        else lo = mid;
    }
}

static void pair_bump(pair_state *s, distance left, distance next) {
    distance last = s->hi-s->lo, pos = integer_index(s->lo,s->hi,next);
    if (s->lo < 0) {
        pair_attempt(s,left,next,REDUCE);
        pair_attempt(s,left,0,REDUCE);
    }
    for (int k=1; k<=4; k*=2)
        if (pos+k <= last && pair_attempt(s,left,integer_at(s->lo,s->hi,pos+k),REDUCE)) return;
    for (int k=1; k<=128 && k<=last; k*=2) {
        pair_attempt(s,left,integer_at(s->lo,s->hi,k-1),REDUCE);
        pair_attempt(s,left,integer_at(s->lo,s->hi,k),REDUCE);
    }
    pair_attempt(s,left,integer_at(s->lo,s->hi,last),REDUCE);
}

/* Signed list elements are int64_t, so the full product fits in distance.
   Probe the two integers enclosing the exact ratio, with no float rounding. */
static void pair_scale(pair_state *s) {
    distance x = s->best[0], y = s->best[1];
    if (!x || !y || (x < 0 && pair_attempt(s,-x,-y,REDUCE))) return;
    distance targets[] = {y > 0 ? s->hi : s->lo, y*2, y*10};
    for (int i=0; i<3; i++) {
        distance t = targets[i];
        if (t < s->lo || t > s->hi || magnitude(t) <= magnitude(y)) continue;
        distance q = magnitude(x*y)/magnitude(t);
        for (distance v=q; v<=q+1 && v<magnitude(x); v++)
            if (pair_attempt(s,x < 0 ? -v : v,t,REDUCE)) return;
    }
}

enum pair_pass {
    DUPLICATES, TRIVIAL, REORDER, DELETE_PREFIX, ZERO_PAIR, SIGNS, MINIMIZE,
    BISECT, INDIVIDUAL, COMMON_OFFSET, TRANSFER, LOWER_PAIR, SCALE, BUMP,
    SHORTEN, NEIGHBORS, NONNEGATIVE_LOWER, NONNEGATIVE_PROBES
};

static void pair_pass(pair_state *s, enum pair_pass pass) {
    distance x = s->best[0], y = s->best[1];
    switch (pass) {
    case DUPLICATES:
        if (x && x == y) {
            pair_attempt(s,0,0,REDUCE);
            pair_search(s,HALVE_BOTH,s->best[0],s->best[1]);
            pair_search(s,SUBTRACT_TWO,s->best[0],s->best[1]);
            pair_search(s,SUBTRACT_ONE,s->best[0],s->best[1]);
        }
        break;
    case ZERO_PAIR:
    case TRIVIAL:
        if (pass == ZERO_PAIR || !s->lo) pair_attempt(s,0,0,REDUCE);
        for (int i=0; i<2; i++) pair_replace(s,i,0,REDUCE);
        break;
    case REORDER: pair_attempt(s,y,x,REDUCE); break;
    case DELETE_PREFIX:
        if (!s->lo) for (int i=0; i<2; i++) pair_replace(s,i,0,REDUCE);
        if (s->adopted >= 500) break;
        for (size_t i=0; i<s->used; i++)
            if (s->seen[i].x[0] == s->best[1]) return;
        /* Neither interrupted deletion completes a pair or enters the cache. */
        for (int i=0; i<2; i++) {
            enum ah_status status = pair_invoke(s,s->best[1],0,1);
            if (s->observe) s->observe(s->ctx,"shrink",status,false);
        }
        break;
    case SIGNS:
        for (int i=0; i<2; i++) {
            pair_replace(s,i,0,REDUCE);
            if (s->best[i] < 0 && pair_replace(s,i,-s->best[i],REDUCE)) pair_offset(s);
        }
        break;
    case MINIMIZE:
        for (int i=0; i<2; i++) {
            s->coordinate = i;
            scalar coordinate = {.ctx=s,.best=s->best[i],.component=pair_lower};
            minimize(&coordinate);
        }
        break;
    case BISECT:
    case INDIVIDUAL:
        for (int i=0; i<2; i++) {
            distance original = s->best[i];
            if (s->lo < 0) pair_replace(s,i,0,REDUCE);
            distance lo = 0, hi = s->best[i];
            while (hi-lo > 1) {
                distance mid = (lo+hi)/2;
                if (pair_replace(s,i,mid,REDUCE)) hi = mid;
                else lo = mid;
            }
            if (pass == INDIVIDUAL && original && s->best[i] == original)
                pair_replace(s,i,original+(original<0 ? 1 : -1),INSPECT);
        }
        break;
    case COMMON_OFFSET: pair_offset(s); break;
    case TRANSFER: pair_balance(s); break;
    case LOWER_PAIR: pair_search(s,TOGETHER,x,y); break;
    case SCALE: pair_scale(s); break;
    case NONNEGATIVE_LOWER:
        pair_search(s,OFFSET_BOTH,x,y);
        x = s->best[0];
        y = s->best[1];
        /* fall through */
    case BUMP:
        if (x) {
            if (x < 0) pair_attempt(s,-x,-y,REDUCE);
            distance pos = integer_index(s->lo,s->hi,x);
            if (!s->lo) pair_attempt(s,0,y,REDUCE);
            pair_bump(s,0,y);
            if (pos > 1) {
                distance previous = integer_at(s->lo,s->hi,pos-1);
                if (!s->lo) pair_attempt(s,previous,y,REDUCE);
                pair_bump(s,previous,y);
            }
        }
        break;
    case SHORTEN:
    case NONNEGATIVE_PROBES:
        for (int i=0; i<2; i++) {
            distance pos = integer_index(s->lo,s->hi,s->best[i]);
            if (pos < s->hi-s->lo) pair_replace(s,i,integer_at(s->lo,s->hi,pos+1),PROBE);
            pair_replace(s,i,integer_at(s->lo,s->hi,s->hi-s->lo),PROBE);
        }
        if (pass == SHORTEN) break;
        /* fall through */
    case NEIGHBORS:
        for (int i=0; i<2; i++) {
            distance pos = integer_index(s->lo,s->hi,s->best[i]);
            enum mode mode = s->lo < 0 ? PROBE : INSPECT;
            for (int d=1; d<=5; d++) {
                if (pos+d <= s->hi-s->lo) pair_replace(s,i,integer_at(s->lo,s->hi,pos+d),mode);
                if (pos >= d) pair_replace(s,i,integer_at(s->lo,s->hi,pos-d),mode);
            }
        }
        break;
    }
}

static bool repeat_pair_pass(enum pair_pass pass, bool is_signed) {
    return pass == DUPLICATES || pass == MINIMIZE || pass == BISECT ||
           pass == INDIVIDUAL || pass == TRANSFER || pass == SCALE ||
           (is_signed && (pass == TRIVIAL || pass == ZERO_PAIR));
}

static bool reduce_pair(ah_case *tc, ah_property fn, void *ctx, ah_observer observe) {
    distance a = tc->tape[0].value, b = tc->tape[1].value;
    pair_state s = {.fn=fn,.ctx=ctx,.observe=observe,.lo=tc->tape[0].lo,.hi=tc->tape[0].hi,
                    .best={a,b},.checkpoint={a,b},.used=1,.capacity=64};
    for (int i=0; i<5; i++) {
        enum ah_status status = pair_invoke(&s,a,b,2);
        if (observe) observe(ctx,"unreported",status,false);
        if (status != AH_FAIL || s.invalid) return false;
    }
    s.seen = malloc(s.capacity*sizeof(*s.seen));
    if (!s.seen) return false;
    s.seen[0] = (pair_entry){{a,b},true};
    if (!s.lo) for (int i=0; i<2; i++)
        if (s.best[i] <= 10) pair_replace(&s,i,0,INSPECT);
    pair_attempt(&s,0,0,REDUCE);
    enum pair_pass crossing[] = {
        DUPLICATES, TRIVIAL, REORDER, DELETE_PREFIX, ZERO_PAIR, SIGNS,
        MINIMIZE, BISECT, INDIVIDUAL, COMMON_OFFSET, TRANSFER, LOWER_PAIR,
        REORDER, SCALE, BUMP, SHORTEN, NEIGHBORS
    };
    enum pair_pass nonnegative[] = {
        DUPLICATES, TRIVIAL, REORDER, DELETE_PREFIX, MINIMIZE, BISECT,
        COMMON_OFFSET, TRANSFER, NONNEGATIVE_LOWER, NONNEGATIVE_PROBES
    };
    enum pair_pass *order = s.lo ? crossing : nonnegative;
    size_t count = (s.lo ? sizeof crossing : sizeof nonnegative)/sizeof *order;
    while (!s.invalid) {
        enum pair_pass improved[sizeof crossing/sizeof *order], idle[sizeof crossing/sizeof *order];
        size_t n = 0, m = 0;
        for (size_t i=0; i<count; i++) {
            unsigned old = s.adopted, before;
            do {
                before = s.adopted;
                pair_pass(&s,order[i]);
            } while (before != s.adopted && repeat_pair_pass(order[i],s.lo < 0));
            if (s.adopted == old) idle[m++] = order[i];
            else improved[n++] = order[i];
        }
        if (!n) break;
        memcpy(order,improved,n*sizeof *order);
        memcpy(order+n,idle,m*sizeof *order);
    }
    free(s.seen);
    for (int i=0; i<2; i++) tc->tape[i].value = s.best[i];
    return !s.invalid;
}
