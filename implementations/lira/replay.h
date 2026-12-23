// Shared layout for the Lira replay routine, JSON transport and direct tests.
struct list_request {
    U count;
    int64_t high;
    int64_t floor, ceiling;
    U length;
    int64_t sum, low;
    int32_t values[96];
    // A nonzero maximum enables interleaved continuation choices.
    U minimum, maximum, state, twice_denominator;
};
struct workspace { U remaining[101]; unsigned char tape[4106]; };
struct replay_devices {
    void (*load)(const unsigned char *,U,U);
    int64_t (*compare)(U,U);
    U (*map)(void);
    struct list_request *list;
};
extern U replay(struct replay_devices *, const unsigned char *, U, struct workspace *);
