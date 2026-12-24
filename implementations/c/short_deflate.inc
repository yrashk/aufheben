/* Single-block zlib writer for the configured V1 tape. Follows the match
   order and Huffman ties of ../cpp/include/hegel/short_deflate.h, based
   on miniz_oxide 0.8.9 (LICENSE.miniz). */
typedef struct { unsigned char data[AH_TAPE_BYTES-1]; unsigned n, bits, used; } writer;
typedef struct { unsigned symbol, value, extra; } token;
typedef struct { unsigned width, bits; } code;

static void put_bits(writer *w, unsigned x, unsigned n) {
    w->bits |= x << w->used;
    w->used += n;
    while (w->used >= 8) {
        if (w->n < sizeof w->data) w->data[w->n++] = w->bits;
        w->bits >>= 8;
        w->used -= 8;
    }
}

static void canonical(code *table, unsigned n) {
    unsigned next = 0;
    for (unsigned width=1; width<=15; width++) {
        next <<= 1;
        for (unsigned i=0; i<n; i++) if (table[i].width == width) {
            unsigned bits = 0;
            for (unsigned j=0; j<width; j++) bits = 2*bits + ((next >> j) & 1);
            table[i].bits = bits;
            next++;
        }
    }
}

static void huffman(code *table, unsigned *weights, unsigned n, unsigned limit) {
    /* Leaves precede internal nodes of equal weight. Keep the leaves
       sorted for reassignment when a code exceeds the width limit. */
    unsigned parent[576] = {0}, weight[576], ranked[288], count = 0;
    for (unsigned i=0; i<n; i++) {
        weight[i] = weights[i];
        if (!weights[i]) continue;
        unsigned j = count++;
        while (j && weights[ranked[j-1]] > weights[i]) {
            ranked[j] = ranked[j-1];
            j--;
        }
        ranked[j] = i;
    }
    unsigned leaf = 0, internal = n;
    for (unsigned i=0; i+1<count; i++) {
        weight[n+i] = 0;
        for (unsigned k=0; k<2; k++) {
            unsigned child = leaf<count && (internal == n+i || weights[ranked[leaf]] <= weight[internal])
                           ? ranked[leaf++] : internal++;
            parent[child] = n+i;
            weight[n+i] += weight[child];
        }
    }
    unsigned bins[16] = {0}, occupied = 0;
    for (unsigned i=0; i<count; i++) {
        unsigned width = count == 1;
        for (unsigned j=ranked[i]; parent[j]; j=parent[j]) width++;
        if (width > limit) width = limit;
        table[ranked[i]].width = width;
        bins[width]++;
        occupied += 1u << (limit-width);
    }
    if (occupied > (1u << limit)) {
        while (occupied > (1u << limit)) {
            unsigned k = limit-1;
            while (!bins[k]) k--;
            bins[limit]--;
            bins[k]--;
            bins[k+1] += 2;
            occupied--;
        }
        unsigned width = limit;
        for (unsigned i=0; i<count; i++) {
            while (!bins[width]) width--;
            table[ranked[i]].width = width;
            bins[width]--;
        }
    }
    canonical(table, n);
}

static void emit_code(writer *w, code c) { put_bits(w, c.bits, c.width); }

static void header(writer *w, code *lit, unsigned nl, code *dist, unsigned nd) {
    static const unsigned order[] = {16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15};
    unsigned sizes[320], frequency[19] = {0}, used = 0;
    token runs[320];
    for (unsigned i=0; i<nl; i++) sizes[i] = lit[i].width;
    for (unsigned i=0; i<nd; i++) sizes[nl+i] = dist[i].width;
    for (unsigned i=0; i<nl+nd;) {
        unsigned v = sizes[i], start = i;
        while (i < nl+nd && sizes[i] == v) i++;
        unsigned n = i-start;
        if (v) { runs[used++] = (token){v,0,0}; n--; }
        while (n>=3) {
            unsigned cap = v ? 6 : 138, k = n < cap ? n : cap;
            runs[used++] = v ? (token){16,k-3,2} : k<=10 ? (token){17,k-3,3} : (token){18,k-11,7};
            n -= k;
        }
        for (unsigned j=0; j<n; j++) runs[used++] = (token){v,0,0};
    }
    for (unsigned i=0; i<used; i++) frequency[runs[i].symbol]++;
    code table[19] = {0};
    huffman(table, frequency, 19, 7);
    unsigned count = 19;
    while (count>4 && !frequency[order[count-1]]) count--;
    put_bits(w,5,3);
    put_bits(w,nl-257,5);
    put_bits(w,nd-1,5);
    put_bits(w,count-4,4);
    for (unsigned i=0; i<count; i++) put_bits(w,table[order[i]].width,3);
    for (unsigned i=0; i<used; i++) {
        emit_code(w,table[runs[i].symbol]);
        put_bits(w,runs[i].value,runs[i].extra);
    }
}

static unsigned match(const unsigned char *data, unsigned n, const unsigned *prior,
                      unsigned i, unsigned *length) {
    unsigned limit = n-i < 258 ? n-i : 258, j = i, distance = 0;
    for (int groups=*length<32 ? 43 : 11; groups && *length<limit; groups--) {
        for (int k=0; k<3; k++) {
            j = prior[j];
            if (!j) return distance;
            if (data[i+*length-1]!=data[j+*length-1] || data[i+*length]!=data[j+*length]) continue;
            unsigned size = 0;
            while (size<limit && data[i+size]==data[j+size]) size++;
            if (size>*length) { *length = size; distance = i-j; }
            break;
        }
    }
    return distance;
}

static unsigned pack(unsigned char *data, unsigned n) {
    static const unsigned lengths[] = {3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258};
    static const unsigned distances[] = {1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145,8193};
    unsigned prior[AH_TAPE_BYTES-1] = {0};
    // Offset zero is the sentinel. Tape positions fit in 16 bits.
    uint16_t heads[32768] = {0};
    for (unsigned i=1; i+2<n; i++) {
        unsigned hash = ((data[i]<<10) ^ (data[i+1]<<5) ^ data[i+2]) & 32767;
        prior[i] = heads[hash];
        heads[hash] = i;
    }
    token items[AH_TAPE_BYTES];
    unsigned count = 0;
    for (unsigned i=0; i<n;) {
        unsigned size = 2, d = match(data,n,prior,i,&size);
        while (d && size<128) {
            unsigned longer = match(data,n,prior,i+1,&size);
            if (!longer) break;
            items[count++] = (token){data[i++],0,0};
            d = longer;
        }
        if (!d) items[count++] = (token){data[i++],0,0};
        else {
            unsigned j = 28;
            while (lengths[j] > size) j--;
            items[count++] = (token){257+j,size,d};
            i += size;
        }
    }
    items[count++] = (token){256,0,0};
    writer w = {.data={0x78,0x9c}, .n=2};
    code lit[288] = {0}, dist[32] = {0};
    if (n<48) {
        put_bits(&w,3,3);
        for (unsigned i=0; i<288; i++) lit[i].width = i<144 ? 8 : i<256 ? 9 : i<280 ? 7 : 8;
        for (unsigned i=0; i<32; i++) dist[i].width = 5;
        canonical(lit,288);
        canonical(dist,32);
    } else {
        unsigned freq[288] = {0}, offsets[32] = {0}, nl = 288, nd = 32;
        for (unsigned i=0; i<count; i++) {
            freq[items[i].symbol]++;
            if (items[i].extra) {
                unsigned j = sizeof distances / sizeof *distances - 1;
                while (distances[j]>items[i].extra) j--;
                offsets[j]++;
            }
        }
        while (nl>257 && !freq[nl-1]) nl--;
        while (nd>1 && !offsets[nd-1]) nd--;
        huffman(lit,freq,nl,15);
        huffman(dist,offsets,nd,15);
        header(&w,lit,nl,dist,nd);
    }
    for (unsigned i=0; i<count; i++) {
        token t = items[i];
        emit_code(&w,lit[t.symbol]);
        if (!t.extra) continue;
        unsigned j = t.symbol-257;
        put_bits(&w,t.value-lengths[j],j<8 || j==28 ? 0 : j/4-1);
        j = sizeof distances / sizeof *distances - 1;
        while (distances[j]>t.extra) j--;
        emit_code(&w,dist[j]);
        put_bits(&w,t.extra-distances[j],j<4 ? 0 : j/2-1);
    }
    if (w.used) put_bits(&w,0,8-w.used);
    if (w.n+4 >= n) return n;
    uLong checksum = adler32(1,data,n);
    for (int i=24; i>=0; i-=8) w.data[w.n++] = checksum >> i;
    memcpy(data,w.data,w.n);
    return w.n;
}
