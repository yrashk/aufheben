// Shared layout for the Lira replay routine, JSON transport and direct tests.
#include <stddef.h>
enum { LIST_LIMIT = 128, COUNT_LIMIT = 1024, TAPE_BYTES = 4 + 10*(COUNT_LIMIT + 1) };
struct list_request {
    U count;
    int64_t high;
    int64_t floor, ceiling;
    U length;
    int64_t sum, low;
    // A nonzero maximum enables interleaved continuation choices.
    U minimum, maximum, state, twice_denominator;
    // Mode 1 reads a count, mode 2 also divides the maximum by it.
    U counted, element_limit;
    int32_t values[COUNT_LIMIT + 1];
    U divisor, sum_readings;
};
struct workspace { U remaining[101]; unsigned char tape[TAPE_BYTES]; };
// Offsets and bounds used by replay.fi.
_Static_assert(offsetof(struct list_request, minimum)==56 &&
               offsetof(struct list_request, twice_denominator)==80 &&
               offsetof(struct list_request, element_limit)==96 &&
               offsetof(struct list_request, divisor)==4208 &&
               offsetof(struct list_request, sum_readings)==4216 && offsetof(struct list_request, values)==104, "list layout");
_Static_assert(6 + 12*LIST_LIMIT <= sizeof(((struct workspace *)0)->tape), "marked tape capacity");
struct replay_devices {
    void (*load)(const unsigned char *,U,U);
    int64_t (*compare)(U,U);
    U (*map)(void);
    struct list_request *list;
};
extern U replay(struct replay_devices *, const unsigned char *, U, struct workspace *);
