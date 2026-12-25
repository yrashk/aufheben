/* Fixed product shapes. Group in first occurrence order, ignoring bounds,
   map coefficients and probabilities. Equal shapes cannot nest. */
typedef struct {
    const ah_product *plan;
    unsigned label[AH_MAX_SPANS], size[AH_MAX_SPANS];
    unsigned active[AH_MAX_SPANS + 2], count;
} groups;

static bool same_shape(const ah_span *spans, unsigned a, unsigned b) {
    unsigned length = spans[a].end - a;
    if (length != spans[b].end - b) return false;
    for (unsigned k = 0; k < length; k++) {
        const ah_span *x = spans+a+k, *y = spans+b+k;
        if (x->kind != y->kind || x->end-a != y->end-b) return false;
    }
    return true;
}

static void group_spans(groups *g) {
    const ah_product *p = g->plan;
    for (unsigned i=0; i<p->count; i++) {
        unsigned j = 0;
        while (j < i && !same_shape(p->spans, i, j)) j++;
        g->label[i] = j;
        g->size[j]++;
    }
    for (unsigned i=0; i<p->count; i++) {
        if (g->size[i] < 2) continue;
        g->active[g->count++] = i;
        /* Primitive draws and their generators have separate labels. */
        if (p->spans[i].kind == 'I' || p->spans[i].kind == 'B' || p->spans[i].kind == 'F')
            g->active[g->count++] = i;
    }
}

static bool copy_span(const groups *g, ah_case *tc, stream *parent, cache *seen) {
    unsigned label = g->active[index_of(parent, g->count)];
    unsigned n = g->size[label];
    unsigned a = index_of(parent, n), b = index_of(parent, n-1);
    if (b >= a) b++;
    const ah_product *p = g->plan;
    unsigned positions[2], found=0, occurrence=0;
    for (unsigned k=label; k<p->count; k++) {
        if (g->label[k] != label) continue;
        if (occurrence == a || occurrence == b) {
            positions[found++] = p->spans[k].first;
            if (found == 2) break;
        }
        occurrence++;
    }
    /* Only the leading constraints gate the copy. Interior misfits
       are repaired as the property consumes the proposed tape. */
    if (found != 2) return false;
    unsigned i = positions[0], j = positions[1];
    choice x = tc->tape[i], y = tc->tape[j];
    if (x.lo != y.lo || x.hi != y.hi || p->probability[i] != p->probability[j] ||
        p->float_width[i] != p->float_width[j])
        return false;
    if (word(parent) >> 63) { unsigned tmp = i; i = j; j = tmp; }
    for (unsigned k=0; k<p->spans[label].width; k++)
        tc->tape[i+k].value = tc->tape[j+k].value;
    if (known(tc, *bucket(seen, tc))) return false;
    tc->product = tc->proposal = true;
    tc->used = 0;
    return true;
}
