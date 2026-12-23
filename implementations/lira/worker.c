// Linux x86-64 device boundary. Lira passes uint64_t words using the SysV ABI.
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// Stable json-c ABI, allowing a build with the runtime package alone.
typedef struct json_object Json;
extern Json *json_tokener_parse(const char *);
extern Json *json_object_object_get(const Json *, const char *);
extern Json *json_object_array_get_idx(const Json *, size_t);
extern size_t json_object_array_length(const Json *);
extern int json_object_get_type(const Json *);
extern double json_object_get_double(const Json *);
extern int64_t json_object_get_int64(const Json *);
extern uint64_t json_object_get_uint64(const Json *);
extern const char *json_object_get_string(Json *);
extern int json_object_put(Json *);
#define get json_object_object_get

typedef uint64_t U;
static U bits(double p) {
    U n;
    memcpy(&n, &p, sizeof n);
    return p == 0 ? 0 : n;
}
static double unit(U x) { return (x >> 11) * 0x1p-53; }
static double x, d, v;
static U transform(U a, U b, U i) {
    static const double shape[] = {.08,.8,.12,2.2,
        .25,.25,.25,.25,.25,.25,.25,.25,.25,.125,.125,.125,.125,.125,.25,.25,4};
    d = shape[i] + (shape[i] < 1) - 1.0/3;
    x = sqrt(-2*log(1-unit(a))) * cos(2*M_PI*unit(b));
    double t = 1 + x/sqrt(9*d);
    v = t*t*t;
    return t > 0;
}
static U compare_density(U unused, U b) {
    (void)unused;
    double u = unit(b);
    return u < 1-0.0331*x*x*x*x || log(u) < 0.5*x*x+d*(1-v+log(v));
}
// Float-only devices. Lira supplies every word and selects each interval.
static double gamma_weights[4];
static U weight(U i, U word) {
    static const double alpha[] = {.08, .8, .12, 2.2};
    gamma_weights[i] = d * v * (i == 3 ? 1 : pow(unit(word), 1 / alpha[i]));
    return 0;
}
static U cutoff(U last) {
    double sum = 0, fraction = 0;
    for (int i=0; i<4; ++i) sum += gamma_weights[i];
    for (U i=0; i<=last; ++i) fraction += gamma_weights[i] / sum;
    return (U)ceil(fraction * 0x1p53);
}
static double outer(double x) {
    double z = log2(1+x) / 13;
    return .5 + .5*z / sqrt(2+z*z);
}
static U tail_mass(U k) {
    double z = log2(257) / 13;
    double density = .35355339059327423 * pow(1 + z*z/2, -1.5) / (13*257*log(2));
    return (U)llround(0x1p44 * (256 + (outer(k + .5) - outer(256)) / density));
}
struct plan;
struct devices { U (*transform)(U,U,U); U (*density)(U,U); U (*event)(U,U,U); U (*counted)(U*,U,U,struct plan*);
                 U (*weight)(U,U); U (*cutoff)(U); U (*tail_mass)(U); };
extern U check(struct devices *, U *, U, U);

#ifdef LAMP_TEST
#include <assert.h>
int main(void) {
    struct devices table = {transform, compare_density, NULL, NULL, NULL, NULL, NULL};
    U state[10] = {[8] = bits(.5), [9] = 255};
    assert(check(&table, state, 42, 9) == 0);
    U saved = state[0];
    assert(saved == 0x0001010000000100);
    assert(check(&table, state, saved, 0) == 0);
    state[9] = 256;
    assert(check(&table, state, saved, 0) == 1);
    assert(check(&table, state, saved + 1, 0) == 2);
    state[8] = bits(0.);
    assert(check(&table, state, saved, 0) == 2);
    state[8] = bits(1.);
    assert(check(&table, state, 0x0000010000000100, 0) == 2);
    // A zero exclusive limit fails for both inputs. Start from a fresh
    // true draw and require a reduced false unless the draw is forced.
    state[9] = 0;
    assert(check(&table, state, 42, 1) == 0 && state[0] == saved);
    state[8] = bits(0.7063400047236161);
    assert(check(&table, state, 1543962, 1) == 0);
    assert(state[0] == 0x0000010000000100);
    assert(check(&table, state, state[0], 0) == 0);
    puts("Lamp reached 255. Saved case passed at the corrected limit.");
}
#elif defined(SELF_TEST)
#include <assert.h>
int main(void) {
    struct devices table = {transform, compare_density, NULL, NULL, NULL, NULL, NULL};
    U state[9] = {[8]=bits(.5)}, child[4];
    assert(check(&table,state,42,2) == 1 && state[0] == 2);
    assert(check(&table,state,42,9) == 0 && state[0] == 3);
    assert(check(&table,state,1462930,3) == 0 && state[0] == 3);
    state[8] = bits(0.706340004723616);
    assert(check(&table,state,1543962,1) == 1);
    state[8] = bits(0.7063400047236161);
    assert(check(&table,state,1543962,1) == 0);
    state[8] = bits(0.);
    assert(check(&table,state,42,1) == 1);
    memcpy(child, state+4, sizeof child);
    state[8] = bits(1.);
    assert(check(&table,state,42,1) == 0);
    assert(memcmp(child, state+4, sizeof child) == 0);
    state[8] = bits(0x1p-1074);
    assert(check(&table,state,42,1) == 1);
    assert(memcmp(child, state+4, sizeof child) != 0);
    memcpy(child, state+4, sizeof child);
    state[8] = bits(.5);
    check(&table,state,42,1);
    assert(memcmp(child, state+4, sizeof child) == 0);
}
#else
// The replay device exposes exact arithmetic and envelope I/O. Lira
// selects the choice, validates the tape, normalizes it and decides the verdict.
#include <gmp.h>
#include <openssl/evp.h>
#include <zlib.h>
enum { TAPE_LIMIT = 1<<20, INTEGER_LIMIT = 4096 };
#include "replay.h"
static mpz_t slots[8]; // raw, low, high, projected, floor, ceiling, scale, offset
static U endpoints, scalar_divisor;

static void import_signed(const unsigned char *p, U n, U negative) {
    mpz_import(slots[0],n,-1,1,0,0,p);
    if (negative) {
        mpz_set_ui(slots[3],0);
        mpz_setbit(slots[3],8*n);
        mpz_sub(slots[0],slots[0],slots[3]);
    }
}
static int64_t compare_slots(U i, U j) { return mpz_cmp(slots[i],slots[j]); }
static U project(void) {
    mpz_mul(slots[3],slots[0],slots[6]);
    mpz_add(slots[3],slots[3],slots[7]);
    return mpz_divisible_ui_p(slots[3],scalar_divisor) ? endpoints : 3;
}


static int read_number(Json *v, int i) {
    if (!v) return 0;
    if (json_object_get_type(v)==5) {
        if (json_object_array_length(v)!=2) return 0;
        const char *tag=json_object_get_string(json_object_array_get_idx(v,0));
        if (!tag || strcmp(tag,"integer")) return 0;
        v=json_object_array_get_idx(v,1);
        if (!v || json_object_get_type(v)!=6) return 0;
    } else if (json_object_get_type(v)!=3) return 0;
    const char *s=json_object_get_string(v);
    return s && strlen(s)<=12000 && !mpz_set_str(slots[i],s,10);
}
static void emit_number(int i) {
    int tagged = !mpz_fits_slong_p(slots[i]) || mpz_cmp_si(slots[i],INT64_MIN)==0;
    if (tagged) fputs("[\"integer\",\"",stdout);
    mpz_out_str(stdout,10,slots[i]);
    if (tagged) fputs("\"]",stdout);
}
extern U pack(void *, const unsigned char *, U, unsigned char *);
static int replay_request(Json *r, Json *p, const char *kind) {
    struct replay_devices devices={import_signed,compare_slots,project,NULL};
    struct list_request list={0};
    struct workspace work;
    const char *text=json_object_get_string(get(r,"blob"));
    int counted=kind && (!strcmp(kind,"counted") || !strcmp(kind,"counted-sum"));
    if (!text || !kind || !get(p,"fail_at") || (strcmp(kind,"integer") && strcmp(kind,"affine") && strcmp(kind,"list") && !counted) ||
        (get(p,"multiple_of") && !strcmp(kind,"list")) || get(p,"even_only") || get(p,"weights") || get(p,"shrink_towards"))
        return 0;
    size_t len=strlen(text);
    if (len<4 || len%4 || len>2*TAPE_LIMIT) return 0;
    unsigned char *decoded=malloc(len), *data=malloc(TAPE_LIMIT);
    U result=0;
    for (int i=0;i<8;i++) mpz_init(slots[i]);
    if (!decoded || !data || !read_number(get(p,"lo"),1) || !read_number(get(p,"hi"),2)) goto done;
    mpz_set_ui(slots[6],1);
    if (!strcmp(kind,"affine") &&
        (!read_number(get(p,"scale"),6) || !read_number(get(p,"offset"),7))) goto done;
    scalar_divisor=1;
    if (!counted && get(p,"multiple_of")) {
        if (!read_number(get(p,"multiple_of"),3) || mpz_sgn(slots[3])<=0 || !mpz_fits_ulong_p(slots[3])) goto done;
        scalar_divisor=mpz_get_ui(slots[3]);
    }
    endpoints=0;
    if (get(p,"fail_at")) {
        if (!read_number(get(p,"fail_at"),4)) goto done;
        endpoints=1;
        if (get(p,"fail_through")) {
            if (!read_number(get(p,"fail_through"),5)) goto done;
            endpoints=2;
        }
    }
    if (counted) {
        list.sum_readings=!strcmp(kind,"counted-sum");
        Json *sized=get(p,"sized");
        if (get(p,"multiple_of")) {
            int64_t divisor=json_object_get_int64(get(p,"multiple_of"));
            if (divisor < 1) goto done;
            list.divisor=divisor;
        }
        if (!endpoints || mpz_sgn(slots[1]) || mpz_sgn(slots[2])<0 ||
            !mpz_fits_sint_p(slots[2]) || !mpz_fits_slong_p(slots[4]) ||
            !mpz_fits_slong_p(slots[5]) || (sized && json_object_get_type(sized)!=1)) goto done;
        list.counted=sized && json_object_get_int64(sized) ? 2 : 1;
        list.high=mpz_get_si(slots[2]);
        list.floor=mpz_get_si(slots[4]);
        list.ceiling=endpoints==2 ? mpz_get_si(slots[5]) : INT64_MAX;
        devices.list=&list;
    } else if (!strcmp(kind,"list")) {
        if (!endpoints || !read_number(get(p,"minimum"),0) || !read_number(get(p,"maximum"),3) ||
            mpz_cmp(slots[0],slots[3])>0 || mpz_sgn(slots[0])<0 || mpz_cmp_ui(slots[3],LIST_LIMIT)>0 ||
            !mpz_fits_sint_p(slots[1]) || !mpz_fits_sint_p(slots[2]) || mpz_cmp(slots[1],slots[2])>0 ||
            !mpz_fits_slong_p(slots[4]) || !mpz_fits_slong_p(slots[5]) ||
            get(p,"unique") || get(p,"element")) goto done;
        list.count=mpz_get_ui(slots[0]);
        if (mpz_cmp(slots[0],slots[3])) {
            list.minimum=list.count;
            list.maximum=mpz_get_ui(slots[3]);
        }
        list.high=mpz_get_si(slots[2]);
        list.low=mpz_get_si(slots[1]);
        list.floor=mpz_get_si(slots[4]);
        list.ceiling=endpoints==2 ? mpz_get_si(slots[5]) : INT64_MAX;
        devices.list=&list;
    }
    int n=EVP_DecodeBlock(decoded,(const unsigned char *)text,len);
    n-=(text[len-1]=='=')+(text[len-2]=='=');
    if (n<2) goto done;
    unsigned char *roundtrip=malloc(len+1);
    if (!roundtrip) goto done;
    int valid=EVP_EncodeBlock(roundtrip,decoded,n)==(int)len && !memcmp(roundtrip,text,len);
    free(roundtrip);
    if (!valid) goto done;
    unsigned long size=TAPE_LIMIT;
    if (decoded[0]==1) {
        if (uncompress(data,&size,decoded+1,n-1)!=Z_OK) goto done;
    } else if (!decoded[0] && n-1<=TAPE_LIMIT) {
        size=n-1;
        memcpy(data,decoded+1,size);
    } else goto done;
    result=replay(&devices,data,size,&work);
    if (result) {
        U length=list.length;
        if (!devices.list) {
            uint32_t width;
            memcpy(&width,work.tape+6,4);
            if (!width || width>INTEGER_LIMIT) { result=0; goto done; }
            length=width+10;
        }
        unsigned char raw[TAPE_BYTES+1]={0}, encoded[4*((TAPE_BYTES+3)/3)+1];
        U scratch[18750]={0};
        U count=pack(scratch,work.tape,length,raw);
        if (!count) {
            raw[0]=0;
            memcpy(raw+1,work.tape,length);
            count=length+1;
        }
        EVP_EncodeBlock(encoded,raw,count);
        printf("{\"blob\":\"%s\",\"event\":{\"phase\":\"final\",\"verdict\":\"%s\",\"draws\":[",
               encoded,result==1?"pass":"fail");
        if (devices.list) {
            if (!list.counted) putchar('[');
            for (U i=0;i<list.count;i++) printf("%s%d",i?",":"",list.values[i]);
            if (!list.counted) putchar(']');
            fputs("],\"choice_nodes\":[",stdout);
            for (U i=0;i<=list.count;i++) {
                if (list.maximum)
                    printf("%s{\"type\":\"boolean\",\"constraints\":{\"p\":%.17g},"
                           "\"value\":%s,\"was_forced\":%s}", i?",":"",
                           1.0-2.0/list.twice_denominator, i<list.count?"true":"false",
                           i<list.minimum || i==list.maximum?"true":"false");
                if (i==list.count) break;
                printf("%s{\"type\":\"integer\",\"value\":%d,\"was_forced\":false,\"constraints\":"
                       "{\"min_value\":%ld,\"max_value\":%ld,\"weights\":null,\"shrink_towards\":0}}",
                       i || list.maximum?",":"",list.values[i],list.low,
                       (int64_t)(list.counted && i ? list.element_limit : (U)list.high));
            }
            puts("]}}");
            goto done;
        }
        emit_number(3);
        fputs("],\"choice_nodes\":[{\"type\":\"integer\",\"value\":",stdout);
        emit_number(0);
        fputs(",\"was_forced\":false,\"constraints\":{\"min_value\":",stdout);
        emit_number(1);
        fputs(",\"max_value\":",stdout);
        emit_number(2);
        puts(",\"weights\":null,\"shrink_towards\":0}}]}}");
    }
done:
    for (int i=0;i<8;i++) mpz_clear(slots[i]);
    free(decoded);
    free(data);
    return result!=0;
}

// The JSON device keeps the tuple shape and serializes the flat tape
// produced by Lira. Only Lira advances the stream or decides a draw.
enum { MAX_LEAVES = 64, MAX_NODES = 35 * MAX_LEAVES };
// Preorder tree. Each scalar contains one primitive. Tuple tags encode arity.
struct node { U tag, start, width; struct node *end; U used; };
static struct node nodes[MAX_NODES], *cursor;
struct group { U count; struct node *members[MAX_LEAVES]; };
static struct group groups[MAX_NODES];

struct plan {
    U streams[8], weights[MAX_LEAVES], length;
    struct group *groups;
    struct node *nodes, *end;
    U *history;
    U group_count, emitted, *source, attempts, *candidate, *proposal;
    U pool[64]; // endpoints plus landmarks within [-1024,1024]
    U scale[MAX_LEAVES], offset[MAX_LEAVES];
    U divisor, maximum, shared, rejected, mode;
    int64_t fail_through;
    U verdict, limit;
    unsigned char envelope[88];
    U fail_at, encoded_length, reductions[256], sum_readings;
};
_Static_assert(sizeof(struct plan)==4424 && sizeof(struct node)==40 &&
               sizeof(struct group)==520, "worker.fi layout");
static Json *program;
static size_t count, position;
static U constraints[MAX_LEAVES];
static double weights[MAX_LEAVES];
static int lower[MAX_LEAVES], upper[MAX_LEAVES];
static U values[MAX_LEAVES], flags[MAX_LEAVES], projected[MAX_LEAVES];
static int64_t scales[MAX_LEAVES], offsets[MAX_LEAVES];
static int first;

static int compile(Json *p, int depth) {
    if (!p || depth > 32 || get(p,"fail_at")) return 0;
    const char *kind = json_object_get_string(get(p,"kind"));
    if (!kind || cursor == nodes+MAX_NODES) return 0;
    struct node *slot = cursor++;
    *slot = (struct node){.start=count};
    if (!strcmp(kind,"tuple")) {
        Json *parts = get(p,"parts");
        if (!parts || json_object_get_type(parts)!=5 || !json_object_array_length(parts)) return 0;
        slot->tag = 1 + json_object_array_length(parts);
        for (size_t i=0; i<json_object_array_length(parts); i++)
            if (!compile(json_object_array_get_idx(parts,i), depth+1)) return 0;
        slot->width = count-slot->start;
        slot->end = cursor;
        return 1;
    }
    if (count == MAX_LEAVES) return 0;
    scales[count]=1;
    offsets[count]=0;
    if (!strcmp(kind,"affine")) {
        Json *scale=get(p,"scale"), *offset=get(p,"offset");
        if (!scale || !offset || json_object_get_type(scale)!=3 ||
            json_object_get_type(offset)!=3 || cursor==nodes+MAX_NODES) return 0;
        int64_t a=json_object_get_int64(scale), b=json_object_get_int64(offset);
        if (a<INT32_MIN || a>INT32_MAX || b<INT32_MIN || b>INT32_MAX) return 0;
        scales[count]=a;
        offsets[count]=b;
        // A map introduces an outer span around the integer and primitive.
        if (nodes+MAX_NODES-cursor<2) return 0;
        *slot=(struct node){UINT64_MAX-2,count,1,cursor+2,0};
        slot=cursor++;
    }
    if (!strcmp(kind,"integer") || !strcmp(kind,"affine")) {
        Json *a = get(p,"lo"), *b = get(p,"hi");
        if (!a || !b || json_object_get_type(a)!=3 || json_object_get_type(b)!=3 ||
            (get(p,"multiple_of") && (depth ||
             json_object_get_type(get(p,"multiple_of"))!=3 || json_object_get_int64(get(p,"multiple_of"))<=0)) ||
            get(p,"even_only") || cursor==nodes+MAX_NODES) return 0;
        int64_t lo = json_object_get_int64(a), hi = json_object_get_int64(b);
        if (lo < -1024 || hi > 1024 || lo > hi) return 0;
        lower[count] = lo;
        upper[count] = hi;
        // Negative tags cannot collide with tuple arities or Boolean labels.
        *slot = (struct node){UINT64_MAX,count,1,cursor+1,0};
        *cursor = (struct node){UINT64_MAX-1,count,1,cursor+1,0};
        cursor++;
        constraints[count++] = (UINT64_C(1)<<63) | ((U)(uint16_t)hi<<16) | (uint16_t)lo;
        return 1;
    }
    double probability = .5;
    if (!strcmp(kind,"weighted")) {
        Json *q = get(p,"p");
        if (!q || (json_object_get_type(q)!=2 && json_object_get_type(q)!=3)) return 0;
        probability = json_object_get_double(q);
        if (!(0 <= probability && probability <= 1)) return 0;
    } else if (strcmp(kind,"boolean")) return 0;
    if (cursor == nodes+MAX_NODES) return 0;
    *slot = (struct node){1,count,1,cursor+1,0};
    *cursor = (struct node){0,count,1,cursor+1,0};
    cursor++;
    constraints[count] = bits(probability);
    weights[count++] = probability;
    return 1;
}

static void print_draw(Json *p) {
    if (strcmp(json_object_get_string(get(p,"kind")),"tuple")) {
        if (constraints[position] >> 63) printf("%lld",(long long)projected[position]);
        else fputs(values[position] ? "true" : "false",stdout);
        position++;
        return;
    }
    Json *parts = get(p,"parts");
    putchar('[');
    for (size_t i=0; i<json_object_array_length(parts); i++) {
        if (i) putchar(',');
        print_draw(json_object_array_get_idx(parts,i));
    }
    putchar(']');
}

static U emit_event(U n, U forced, U mapped) {
    projected[position] = mapped;
    values[position] = n;
    flags[position++] = forced;
    if (position < count) return 1;
    printf("%s{\"draws\":[", first ? "" : ",");
    position = 0;
    print_draw(program);
    position = 0;
    // Integer slots normally pass zero for forced. Filtered scalars use
    // that output word for their rejection verdict instead.
    printf("],\"phase\":\"generate\",\"verdict\":\"%s\",\"choice_nodes\":[",
           forced && (constraints[0] >> 63) && count == 1 ? "reject" : "pass");
    for (size_t i=0; i<count; i++) {
        if (constraints[i] >> 63) {
            printf("%s{\"type\":\"integer\",\"constraints\":{\"min_value\":%d,\"max_value\":%d,"
                   "\"shrink_towards\":0,\"weights\":null},\"value\":%d,\"was_forced\":false}",
                   i ? "," : "", lower[i],upper[i],(int)values[i]);
            continue;
        }
        printf("%s{\"type\":\"boolean\",\"constraints\":{\"p\":%.17e},"
               "\"value\":%s,\"was_forced\":%s}", i ? "," : "", weights[i],
               values[i] ? "true" : "false", flags[i] ? "true" : "false");
    }
    fputs("]}",stdout);
    first = 0;
    return 1;
}
static U emit_count(U *row, U length, U phase, struct plan *state) {
    static const char *phases[]={"generate","unreported","shrink","shrink","final"};
    static const char *verdicts[]={"pass","reject","fail","interrupted"};
    printf("%s{\"draws\":[", first ? "" : ",");
    for (U i=0; i<length; i++) printf("%s%lu",i?",":"",row[i]);
    printf("],\"phase\":\"%s\",\"verdict\":\"%s\",",phases[phase],verdicts[state->verdict]);
    if (phase==2 || phase==3) printf("\"accepted\":%s,",phase==3?"true":"false");
    if (phase==1) {
        fputs("\"choice_nodes\":null}",stdout);
    } else {
        fputs("\"choice_nodes\":[",stdout);
        for (U i=0; i<length; i++)
            printf("%s{\"type\":\"integer\",\"constraints\":{\"min_value\":0,\"max_value\":%lu,"
                   "\"shrink_towards\":0,\"weights\":null},\"value\":%lu,\"was_forced\":false}",
                   i ? "," : "", i ? state->limit : state->maximum, row[i]);
        fputs("]}",stdout);
    }
    first = 0;
    return 1;
}

static int counted_request(struct devices *table, Json *p, Json *seed, U budget, int total) {
    int64_t hi=json_object_get_int64(get(p,"hi"));
    int64_t divisor=get(p,"multiple_of") ? json_object_get_int64(get(p,"multiple_of")) : 1;
    int64_t start=json_object_get_int64(get(p,"fail_at"));
    if (total) {
        Json *shrink=get(p,"shrink");
        if (!get(p,"fail_at") || start<0 || !get(p,"lo") ||
            !shrink || json_object_get_type(shrink)!=1) return 0;
        if (json_object_get_int64(shrink)) {
            if (start>1 || (budget==1 && hi>10)) return 0;
            if (start==1 && (hi<1 || hi>10 || divisor!=1)) return 0;
            total=2;
        } else if (hi<1 || hi>10 || budget>24) return 0;
    } else if (start<0 || start>10 || (start>0 && hi>10)) return 0;
    if (!seed || !budget || budget>100 || !get(p,"hi") || hi<0 || hi>65 ||
        json_object_get_int64(get(p,"lo")) || divisor<1 ||
        (get(p,"fail_through") && (!get(p,"fail_at") || json_object_get_int64(get(p,"fail_through"))<start)) ||
        get(p,"even_only") || get(p,"suppress_filter")) return 0;
    // Before a last rejection, at most 458 + 100 * valid rejects fit.
    U rows=459 + 101*budget;
    U *storage=calloc((rows+1)*66,sizeof(U));
    if (!storage) return 0;
    struct plan state={.history=storage, .candidate=storage, .proposal=storage+rows*66,
        .fail_at=start, .fail_through=!get(p,"fail_at") ? -1 : get(p,"fail_through") ?
            json_object_get_int64(get(p,"fail_through")) : INT64_MAX,
        .sum_readings=total,
        .divisor=divisor, .maximum=hi, .shared=json_object_get_int64(get(p,"sized"))};
    first=1;
    fputs("{\"trace\":[",stdout);
    U status=check(table,state.streams,json_object_get_uint64(seed),budget);
    if (status==4) {
        puts("],\"error\":\"unit reduction requires a positive first reading\"}");
    } else if (status==3) {
        unsigned char encoded[121], compressed[88];
        U scratch[18750]={0};
        U size=pack(scratch,state.envelope+1,state.encoded_length-1,compressed);
        if (size) EVP_EncodeBlock(encoded,compressed,size);
        else EVP_EncodeBlock(encoded,state.envelope,state.encoded_length);
        fputs("],\"result\":{\"status\":\"fail\",\"draws\":[",stdout);
        for (U i=0; i<=state.proposal[0]; i++) printf("%s%lu",i?",":"",state.proposal[i]);
        printf("],\"blob\":\"%s\"}}\n",encoded);
    } else puts(status==2 ? "],\"result\":{\"status\":\"health_check\",\"check\":\"filter_too_much\"}}"
                   : "],\"result\":{\"status\":\"pass\"}}");
    free(storage);
    return 1;
}

int main(void) {
    struct devices table = {transform, compare_density, emit_event, emit_count, weight, cutoff, tail_mass};
    char *line = NULL;
    size_t size = 0;
    while (getline(&line, &size, stdin) > 0) {
        Json *r = json_tokener_parse(line), *p = get(r,"program"), *seed = get(r,"seed");
        const char *kind = json_object_get_string(get(p,"kind"));
        U budget = json_object_get_uint64(get(r,"budget"));
        if (seed && json_object_get_type(seed)==5)
            seed = json_object_array_get_idx(seed,1);
        program = p;
        count = position = 0;
        cursor = nodes;
        U *history;
        const char *op = json_object_get_string(get(r,"op"));
        if (op && !strcmp(op,"replay")) {
            if (!replay_request(r,p,kind)) puts("{\"error\":\"unsupported or invalid replay\"}");
        } else if (kind && (!op || !strcmp(op,"run")) &&
                   (!strcmp(kind,"counted") || !strcmp(kind,"counted-sum"))) {
            if (!counted_request(&table,p,seed,budget,!strcmp(kind,"counted-sum"))) puts("{\"error\":\"unsupported counted program\"}");
        } else if (!kind || get(r,"op") || !seed || !budget || budget>100000 ||
            !compile(p,0) || !(history = calloc((budget+1)*count,sizeof(U)))) {
            puts("{\"error\":\"unsupported program\"}");
        } else {
            struct plan state = {.length=count, .nodes=nodes, .end=cursor,
                                 .groups=groups, .history=history,
                                 .candidate=history, .proposal=history+budget*count};
            for (size_t i=0; i<count; i++) {
                state.weights[i] = constraints[i];
                state.scale[i] = scales[i];
                state.offset[i] = offsets[i];
            }
            first = 1;
            fputs("{\"trace\":[",stdout);
            if ((!strcmp(kind,"integer") || !strcmp(kind,"affine")) && get(p,"multiple_of")) {
                state.maximum = json_object_get_uint64(get(p,"multiple_of"));
                state.shared = json_object_get_int64(get(p,"suppress_filter"));
            }
            U status = check(&table,state.streams,json_object_get_uint64(seed),budget);
            free(history);
            if (status == 2) puts("],\"result\":{\"status\":\"health_check\",\"check\":\"filter_too_much\"}}");
            else if (status == 3) puts("],\"result\":{\"status\":\"unsatisfiable\"}}");
            else puts("],\"result\":{\"status\":\"pass\"}}");
        }
        json_object_put(r);
        fflush(stdout);
    }
    free(line);
}
#endif
