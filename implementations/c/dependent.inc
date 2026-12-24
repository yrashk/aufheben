/* Exact replay needs ordering and divisibility, even when the sampled
   integer type cannot represent the requested bounds. */
static bool dependent_replay(json *input, json *obj, const program *p, bool observe) {
    json *blob = json_object_object_get(input,"blob");
    const char *lo = decimal(json_object_object_get(obj,"lo"));
    const char *hi = decimal(json_object_object_get(obj,"hi"));
    const char *floor = decimal(json_object_object_get(obj,"fail_at"));
    const char *ceiling = decimal(json_object_object_get(obj,"fail_through"));
    if (!json_object_is_type(blob,json_type_string) ||
        !valid_decimal(lo,SIZE_MAX) || !valid_decimal(hi,SIZE_MAX) ||
        !valid_decimal(floor,SIZE_MAX) || (p->bounded && !valid_decimal(ceiling,SIZE_MAX)) ||
        decimal_order(lo,hi)>0) return false;

    ah_decimal values[3];
    ah_result replay;
    if (!ah_integer_prefix(json_object_get_string(blob),values,3,&replay)) goto miss;
    const char *a = values[0], *b = values[1], *x = values[2];
    bool reverse = decimal_order(a,b)>0;
    const char *left = reverse ? b : a, *right = reverse ? a : b;
    if (decimal_order(left,lo)<0 || decimal_order(right,hi)>0 ||
        decimal_order(x,left)<0 || decimal_order(x,right)>0) goto miss;
    ah_decimal residue;
    bool reject = (p->even && !divisible(x,2)) ||
                  (p->divisor && !divisible(x,p->divisor)) ||
                  (p->map && !large_multiple(x,p->map->large_divisor,residue));
    if (reject && !observe) goto miss;
    bool fail = decimal_order(x,floor)>=0 && (!p->bounded || decimal_order(x,ceiling)<=0);
    printf("{\"blob\":\"%s\",\"event\":{\"phase\":\"final\",\"verdict\":\"%s\",\"draws\":[",
           replay.blob,reject ? "reject" : fail ? "fail" : "pass");
    print_image(a); putchar(','); print_image(b); putchar(','); print_image(x);
    printf("],\"choice_nodes\":[");
    for (unsigned i=0; i<3; i++) {
        if (i) putchar(',');
        printf("{\"type\":\"integer\",\"value\":");
        print_image(values[i]);
        printf(",\"was_forced\":false,\"constraints\":{\"weights\":null,\"shrink_towards\":0,\"min_value\":");
        print_image(i==2 ? left : lo);
        printf(",\"max_value\":");
        print_image(i==2 ? right : hi);
        printf("}}");
    }
    puts("]}}");
    return true;
miss:
    puts("{\"error\":\"did not reproduce\"}");
    return true;
}
