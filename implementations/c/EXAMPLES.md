# More examples

## Does moving forward keep an index inside a circular buffer?

<!-- example:dependent-index:2 -->

### Motivation

The last valid index depends on the buffer length. Drawing the two
independently could send an invalid starting index to the operation.

### The property

For any positive length up to twenty, choose a valid index. Moving
forward by one with wraparound must leave the result within bounds.

### Implementation

Open [index.c](index.c). The second draw uses the first draw as part
of its upper bound. Both endpoints are inclusive.

```c
#include "hegel.h"
#include <stdio.h>

static bool wrap(ah_case *tc, void *ctx) {
    int length = ah_int(tc, 1, 20);
    // The upper bound is inclusive. Recompute it whenever length changes.
    int i = ah_int(tc, 0, length - 1);
    int next = (i + 1) % length;
    int *pair = ctx;
    pair[0] = length;
    pair[1] = i;
    return 0 <= next && next < length;
}

int main(void) {
    int pair[2];
    ah_result result = ah_check(wrap, pair, 3, 100);
    if (result.status == AH_FAIL)
        printf("length %d, index %d\n", pair[0], pair[1]);
    return result.status;
}
```

### Run it

After the main guide's setup, compile and run the example.

```sh
make build/index
./build/index
```

Expect a quiet exit after 100 cases.

### Break it

Remove `% length`, then rebuild and rerun. The output is
`length 1, index 0`. Restore the remainder operation.

### Understand the result

A one-slot buffer is already at its last element. Incrementing zero
gives one, outside the buffer. Taking the remainder brings it back to
zero. During reduction each candidate length determines the legal
indices again.

### Explore further

A cursor that never moves also stays in range. Require `next == i + 1`
before the last slot and `next == 0` at the last slot. Try replacing
the operation with `next = i` to distinguish the two properties.
