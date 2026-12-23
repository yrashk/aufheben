// Shared layout for the Lira replay routine, JSON transport and direct tests.
#include <stddef.h>
enum { LIST_LIMIT = 128 };
struct list_request {
    U count;
    int64_t high;
    int64_t floor, ceiling;
    U length;
    int64_t sum, low;
    int32_t values[LIST_LIMIT];
    // A nonzero maximum enables interleaved continuation choices.
    U minimum, maximum, state, twice_denominator;
    // Mode 1 reads a count, mode 2 also divides the maximum by it.
    U counted, element_limit;
};
struct workspace { U remaining[101]; unsigned char tape[4106]; };
// Offsets and bounds used by replay.fi.
_Static_assert(offsetof(struct list_request, minimum)==568 &&
               offsetof(struct list_request, twice_denominator)==592 &&
               offsetof(struct list_request, element_limit)==608, "list layout");
_Static_assert(6 + 12*LIST_LIMIT <= sizeof(((struct workspace *)0)->tape), "marked tape capacity");
struct replay_devices {
    void (*load)(const unsigned char *,U,U);
    int64_t (*compare)(U,U);
    U (*map)(void);
    struct list_request *list;
};
extern U replay(struct replay_devices *, const unsigned char *, U, struct workspace *);
