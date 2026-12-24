/* Fixed-length, zero-based integer pairs. Follow the Java ListShrink
   schedule, including probes that can be adopted later from the cache. */
typedef struct { distance x[2]; bool failed; } pair_entry;
typedef struct {
    ah_property fn;
    ah_observer observe;
    void *ctx;
    distance best[2], checkpoint[2], hi;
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
    if (s->invalid || s->adopted >= 500 || a < 0 || b < 0 || a > s->hi || b > s->hi)
        return false;
    bool better = a < s->best[0] || (a == s->best[0] && b < s->best[1]);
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

enum pair_move { HALVE_BOTH, SUBTRACT_TWO, SUBTRACT_ONE, OFFSET_BOTH };
static bool pair_move(pair_state *s, enum pair_move move, distance a, distance b, distance k) {
    if (move == OFFSET_BOTH) return pair_attempt(s,a-k,b-k,REDUCE);
    distance value = move == HALVE_BOTH ? (k >= 64 ? 0 : a >> k)
        : s->best[0] - (move == SUBTRACT_TWO ? 2*k : k);
    return pair_attempt(s,value,value,REDUCE);
}

static void pair_search(pair_state *s, enum pair_move move) {
    distance a = s->best[0], b = s->best[1], k = 1;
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
    pair_search(s,OFFSET_BOTH);
    s->changed = 0;
    memcpy(s->checkpoint,s->best,sizeof(s->best));
}

/* The scalar passes choose distances. The pair owns the complete
   recording, cache, observer and any coupled change to the other side. */
static bool pair_lower(scalar *coordinate, distance value, bool prefix) {
    pair_state *s = coordinate->ctx;
    bool ok = pair_replace(s,s->coordinate,value,REDUCE);
    if (ok && !prefix) pair_offset(s);
    coordinate->best = s->best[s->coordinate];
    return ok;
}

static void pair_balance(pair_state *s) {
    distance total = s->best[0]+s->best[1];
    distance lo = 0, hi = s->best[0];
    if (pair_attempt(s,0,total,REDUCE)) return;
    while (hi-lo > 1) {
        distance mid = (lo+hi)/2;
        if (pair_attempt(s,mid,total-mid,REDUCE)) hi = mid;
        else lo = mid;
    }
}

static void pair_bump(pair_state *s, distance left, distance next) {
    for (int k=1; k<=4; k*=2)
        if (pair_attempt(s,left,next+k,REDUCE)) return;
    for (int k=1; k<=128 && k<=s->hi; k*=2) {
        pair_attempt(s,left,k-1,REDUCE);
        pair_attempt(s,left,k,REDUCE);
    }
    pair_attempt(s,left,s->hi,REDUCE);
}

static void pair_pass(pair_state *s, int pass) {
    unsigned old;
    switch (pass) {
    case 0: /* Equal values can move together. */
        while (s->best[0] && s->best[0] == s->best[1]) {
            old = s->adopted;
            pair_attempt(s,0,0,REDUCE);
            pair_search(s,HALVE_BOTH);
            pair_search(s,SUBTRACT_TWO);
            pair_search(s,SUBTRACT_ONE);
            if (old == s->adopted) break;
        }
        break;
    case 1:
        pair_attempt(s,0,0,REDUCE);
        for (int i=0; i<2; i++) pair_replace(s,i,0,REDUCE);
        break;
    case 2: pair_attempt(s,s->best[1],s->best[0],REDUCE); break;
    case 3:
        for (int i=0; i<2; i++) pair_replace(s,i,0,REDUCE);
        if (s->adopted >= 500) break;
        for (size_t i=0; i<s->used; i++)
            if (s->seen[i].x[0] == s->best[1]) return;
        /* Neither interrupted deletion completes a pair or enters the cache. */
        for (int i=0; i<2; i++) {
            enum ah_status status = pair_invoke(s,s->best[1],0,1);
            if (s->observe) s->observe(s->ctx,"shrink",status,false);
        }
        break;
    case 4:
        do {
            old = s->adopted;
            for (int i=0; i<2; i++) {
                s->coordinate = i;
                scalar coordinate = {.ctx=s,.best=s->best[i],.component=pair_lower};
                minimize(&coordinate);
            }
        } while (old != s->adopted);
        break;
    case 5:
        do {
            old = s->adopted;
            for (int i=0; i<2; i++) {
                distance lo = 0, hi = s->best[i];
                while (hi-lo > 1) {
                    distance mid = (lo+hi)/2;
                    if (pair_replace(s,i,mid,REDUCE)) hi = mid;
                    else lo = mid;
                }
            }
        } while (old != s->adopted);
        break;
    case 6: pair_offset(s); break;
    case 7:
        do {
            old = s->adopted;
            pair_balance(s);
        } while (old != s->adopted);
        break;
    case 8: {
        pair_search(s,OFFSET_BOTH);
        distance left = s->best[0], next = s->best[1];
        if (left) {
            pair_attempt(s,0,next,REDUCE);
            pair_bump(s,0,next);
            if (left > 1) {
                pair_attempt(s,left-1,next,REDUCE);
                pair_bump(s,left-1,next);
            }
        }
        break;
    }
    case 9:
        for (int i=0; i<2; i++) {
            pair_replace(s,i,s->best[i]+1,PROBE);
            pair_replace(s,i,s->hi,PROBE);
        }
        for (int i=0; i<2; i++) for (int d=1; d<=5; d++) {
            pair_replace(s,i,s->best[i]+d,INSPECT);
            pair_replace(s,i,s->best[i]-d,INSPECT);
        }
        break;
    }
}

static bool reduce_pair(ah_case *tc, ah_property fn, void *ctx, ah_observer observe) {
    distance a = tc->tape[0].value, b = tc->tape[1].value;
    pair_state s = {.fn=fn,.ctx=ctx,.observe=observe,.hi=tc->tape[0].hi,
                    .best={a,b},.checkpoint={a,b},.used=1,.capacity=64};
    for (int i=0; i<5; i++) {
        enum ah_status status = pair_invoke(&s,a,b,2);
        if (observe) observe(ctx,"unreported",status,false);
        if (status != AH_FAIL || s.invalid) return false;
    }
    s.seen = malloc(s.capacity*sizeof(*s.seen));
    if (!s.seen) return false;
    s.seen[0] = (pair_entry){{a,b},true};
    for (int i=0; i<2; i++) if (s.best[i] <= 10) pair_replace(&s,i,0,INSPECT);
    pair_attempt(&s,0,0,REDUCE);
    int order[] = {0,1,2,3,4,5,6,7,8,9};
    while (!s.invalid) {
        int improved[10], idle[10], n = 0, m = 0;
        for (int i=0; i<10; i++) {
            unsigned old = s.adopted;
            pair_pass(&s,order[i]);
            if (s.adopted == old) idle[m++] = order[i];
            else improved[n++] = order[i];
        }
        if (!n) break;
        memcpy(order,improved,n*sizeof(int));
        memcpy(order+n,idle,m*sizeof(int));
    }
    free(s.seen);
    for (int i=0; i<2; i++) tc->tape[i].value = s.best[i];
    return !s.invalid;
}
