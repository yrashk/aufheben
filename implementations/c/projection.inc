/* Affine maps change the displayed integer, never the raw choice. Keep
   coefficients as borrowed decimal strings for the lifetime of the request. */
enum { COEFF_DIGITS = 512, RAW_SPACE = AH_BITS/3 + 4, IMAGE_DIGITS = COEFF_DIGITS + RAW_SPACE };
typedef struct {
    const char *scale, *offset;
    char image[IMAGE_DIGITS+2];
} projection;

static bool valid_decimal(const char *s, size_t max) {
    if (*s == '-') s++;
    size_t n = strspn(s,"0123456789");
    return n && n <= max && !s[n] && (n == 1 || *s != '0');
}

static int decimal_order(const char *a, const char *b) {
    bool neg = *a == '-';
    if (neg != (*b == '-')) return neg ? -1 : 1;
    size_t n = strlen(a), m = strlen(b);
    int cmp = n == m ? strcmp(a,b) : n > m ? 1 : -1;
    return neg ? -cmp : cmp;
}

static void project_into(const char *a, const char *b, wide raw,
                         int *cols, size_t width, char *image) {
    int sign = (raw < 0) == (*a == '-') ? 1 : -1;
    int bias = *b == '-' ? -1 : 1;
    a += *a == '-';
    b += *b == '-';
    /* Units first. Each raw digit contributes at most 81 per column. */
    memset(cols, 0, width*sizeof *cols);
    for (size_t j=strlen(b), i=0; j; i++) cols[i] = bias*(b[--j]-'0');
    uwide x = raw < 0 ? -(uwide)raw : (uwide)raw;
    size_t n = strlen(a);
    for (size_t i=0; x; i++, x/=10)
        for (size_t j=0; j<n; j++)
            cols[i+j] += sign*(int)(x%10)*(a[n-j-1]-'0');

    /* A negative carry past the guard digits means the answer is
       negative. Normalize once more with reversed signs for its magnitude. */
    for (int polarity=1; polarity>=-1; polarity-=2) {
        int carry = 0;
        char *s = image + width + 1;
        *s = 0;
        for (size_t i=0; i<width; i++) {
            int sum = polarity*cols[i]+carry;
            int digit = (sum%10+10)%10;
            carry = (sum-digit)/10;
            *--s = '0'+digit;
        }
        if (carry < 0) continue;
        while (*s == '0' && s[1]) s++;
        if (polarity < 0) *--s = '-';
        memmove(image,s,strlen(s)+1);
        return;
    }
}

static void project(projection *p, wide raw) {
    int cols[IMAGE_DIGITS];
    project_into(p->scale, p->offset, raw, cols, IMAGE_DIGITS, p->image);
}

/* Scalar requests reuse one scratch area across every shrink attempt. */
typedef struct {
    const char *scale, *offset, *large_divisor;
    size_t width;
    int *cols;
    char *image;
} scalar_projection;

static bool prepare_projection(scalar_projection *map, const char *scale, const char *offset) {
    if (!valid_decimal(scale, SIZE_MAX) || !valid_decimal(offset, SIZE_MAX)) return false;
    size_t n = strlen(scale), m = strlen(offset);
    /* Allow the full raw magnitude, carry and sign guard. */
    if (n > SIZE_MAX/sizeof(int)-RAW_SPACE || m > SIZE_MAX/sizeof(int)-RAW_SPACE) return false;
    map->scale = scale;
    map->offset = offset;
    map->width = (n > m ? n : m) + RAW_SPACE;
    map->cols = malloc(map->width * sizeof *map->cols);
    map->image = malloc(map->width + 2);
    return map->cols && map->image;
}

static void print_image(const char *s) {
    if (decimal_order(s,"-9223372036854775808") <= 0 ||
        decimal_order(s,"9223372036854775808") >= 0)
        printf("[\"integer\",\"%s\"]",s);
    else fputs(s,stdout);
}

/* A decimal image can be much wider than either the raw choice or the
   divisor. Keep only its residue. Each sum of two residues fits uwide
   because the divisor is a positive signed wide. */
static bool divisible(const char *s, uwide divisor) {
    uwide r = 0;
    if (*s == '-') s++;
    for (; *s; s++) {
        unsigned digit = *s-'0';
        if (divisor <= (uwide)-1/10) {
            r = (10*r + digit) % divisor;
        } else {
            uwide twice = (r+r) % divisor;
            uwide four = (twice+twice) % divisor;
            uwide eight = (four+four) % divisor;
            r = ((eight+twice) % divisor + digit) % divisor;
        }
    }
    return r == 0;
}

/* For divisors wider than the sampler, perform decimal long division.
   Projection has finished, so the column storage is available as a
   byte buffer. The residue never needs more digits than the image. */
static bool large_multiple(scalar_projection *map) {
    const char *d = map->large_divisor, *s = map->image;
    char *r = (char *)map->cols;
    size_t n = strlen(d), used = 0;
    if (*s == '-') s++;
    for (; *s; s++) {
        if (!used && *s == '0') continue;
        r[used++] = *s;
        /* The previous residue was below d, so subtract at most nine times. */
        while (used > n || (used == n && memcmp(r,d,n) >= 0)) {
            int borrow = 0;
            size_t j = n;
            for (size_t i=used; i; i--) {
                int v = r[i-1] - '0' - borrow;
                if (j) v -= d[--j] - '0';
                borrow = v < 0;
                r[i-1] = '0' + v + 10*borrow;
            }
            size_t skip = 0;
            while (skip < used && r[skip] == '0') skip++;
            used -= skip;
            if (skip) memmove(r,r+skip,used);
        }
    }
    return used == 0;
}
