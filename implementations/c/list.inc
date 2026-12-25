/* Integer lists, including the choice slots of forced boundaries. */
double ah_continue_probability(unsigned minimum, unsigned maximum) {
    return 1 - 1/(2 + fmin(fmax(minimum, 5), (maximum-minimum)/2.0));
}

static bool more(ah_case *tc, unsigned n, unsigned minimum, unsigned maximum) {
    if (minimum == maximum) return n < maximum;
    bool forced = n < minimum || n == maximum;
    if (tc->markers >= 65 || (!forced && tc->used >= tc->limit)) {
        tc->invalid = true;
        return false;
    }
    tc->markers++;
    choice *slot = &tc->tape[tc->used++];
    bool value;
    if (forced) value = n < minimum;
    else if (tc->replay || (tc->proposal && tc->used <= tc->prefix)) {
        if (!slot->flag || slot->unsupported) {
            tc->invalid = true;
            return false;
        }
        value = slot->value;
    } else {
        unsigned threshold = 256*(1-ah_continue_probability(minimum, maximum));
        value = !tc->simple && (word(&tc->rng) & 255) >= threshold;
    }
    *slot = (choice){true, value, forced && value, !forced || value, false, false};
    return value;
}

static unsigned integer_list(ah_case *tc, unsigned minimum, unsigned maximum,
                             wide lo, wide hi, i64 *signed_out, u64 *unsigned_out) {
    if (minimum > maximum || maximum > 64 ||
        lo > hi || (maximum && !signed_out && !unsigned_out)) {
        tc->invalid = true;
        return 0;
    }
    unsigned start = tc->used, n = 0;
    while (!tc->invalid && more(tc, n, minimum, maximum)) {
        if (unsigned_out) unsigned_out[n++] = ah_uint(tc, lo, hi);
        else signed_out[n++] = ah_int(tc, lo, hi);
    }
    if (!start && !tc->invalid) tc->list_end = tc->used;
    return n;
}

unsigned ah_int_list(ah_case *tc, unsigned minimum, unsigned maximum,
                     i64 lo, i64 hi, i64 *values) {
    return integer_list(tc, minimum, maximum, lo, hi, values, NULL);
}

unsigned ah_uint_list(ah_case *tc, unsigned minimum, unsigned maximum,
                      u64 lo, u64 hi, u64 *values) {
    return integer_list(tc, minimum, maximum, lo, hi, NULL, values);
}

/* Repeated integer draws have both generator and primitive spans.
   A list additionally has marker choices outside its element spans. */
static bool copyable(const ah_case *tc) {
    if (tc->has_float) return false;
    if (tc->list_end) return tc->list_end == tc->used;
    if (tc->used < 2) return false;
    for (unsigned i=0; i<tc->used; i++) if (tc->tape[i].flag) return false;
    return true;
}

/* Copy one element onto another with the same constraints. Compare the
   complete tape before spending a child stream on a new candidate. */
typedef struct history {
    struct history *next;
    unsigned n;
    wide values[];
} history;

enum { BUCKETS = 1024 };
typedef struct { history *bucket[BUCKETS]; } cache;

static history **bucket(cache *seen, const ah_case *tc) {
    u64 hash = tc->used;
    for (unsigned i=0; i<tc->used; i++) hash = (hash ^ (u64)tc->tape[i].value)*1099511628211ULL;
    return &seen->bucket[(hash ^ (hash >> 32)) % BUCKETS];
}

static bool known(const ah_case *tc, const history *seen) {
    for (; seen; seen=seen->next) {
        if (tc->used != seen->n) continue;
        unsigned i = 0;
        while (i < tc->used && tc->tape[i].value == seen->values[i]) i++;
        if (i == tc->used) return true;
    }
    return false;
}

static bool copy_element(ah_case *tc, stream *parent, cache *seen) {
    unsigned positions[64], n = 0;
    for (unsigned i=0; i<tc->used; i++)
        if (!tc->tape[i].flag) positions[n++] = i;
    if (n < 2) return false;
    index_of(parent, 2); /* integer generator and primitive spans coincide */
    unsigned a = index_of(parent, n), b = index_of(parent, n-1);
    if (b >= a) b++;
    if (b < a) { unsigned t = a; a = b; b = t; }
    choice x = tc->tape[positions[a]], y = tc->tape[positions[b]];
    if (x.lo != y.lo || x.hi != y.hi) return false;
    if (word(parent) >> 63) tc->tape[positions[b]] = tc->tape[positions[a]];
    else tc->tape[positions[a]] = tc->tape[positions[b]];
    if (known(tc, *bucket(seen, tc))) return false;
    tc->proposal = true;
    tc->prefix = tc->used;
    tc->list_end = 0;
    tc->used = tc->markers = 0;
    return true;
}
