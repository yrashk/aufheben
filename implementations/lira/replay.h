// Shared layout for the Lira replay routine, JSON transport and direct tests.
struct list_request {
    U count, high;
    int64_t floor, ceiling;
    U length, sum;
    unsigned char values[10];
};
struct workspace { U remaining[101]; unsigned char tape[4106]; };
struct replay_devices {
    void (*load)(const unsigned char *,U,U);
    int64_t (*compare)(U,U);
    U (*map)(void);
    struct list_request *list;
};
extern U replay(struct replay_devices *, const unsigned char *, U, struct workspace *);
