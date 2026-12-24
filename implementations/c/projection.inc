/* Tuple maps change the displayed integer, never the raw choice. Keep
   coefficients as borrowed decimal strings for the lifetime of the request. */
enum { COEFF_DIGITS = 512, IMAGE_DIGITS = COEFF_DIGITS + 60 };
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

static void project(projection *p, wide raw) {
    const char *a = p->scale, *b = p->offset;
    int sign = (raw < 0) == (*a == '-') ? 1 : -1;
    int bias = *b == '-' ? -1 : 1;
    a += *a == '-';
    b += *b == '-';
    /* Units first. At most 58 raw digits contribute to a column. */
    int cols[IMAGE_DIGITS] = {0};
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
        char *s = p->image + IMAGE_DIGITS + 1;
        *s = 0;
        for (size_t i=0; i<IMAGE_DIGITS; i++) {
            int sum = polarity*cols[i]+carry;
            int digit = (sum%10+10)%10;
            carry = (sum-digit)/10;
            *--s = '0'+digit;
        }
        if (carry < 0) continue;
        while (*s == '0' && s[1]) s++;
        if (polarity < 0) *--s = '-';
        memmove(p->image,s,strlen(s)+1);
        return;
    }
}

static void print_image(const char *s) {
    if (decimal_order(s,"-9223372036854775808") <= 0 ||
        decimal_order(s,"9223372036854775808") >= 0)
        printf("[\"integer\",\"%s\"]",s);
    else fputs(s,stdout);
}
