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

Open [examples/index.c](index.c). The second draw uses the first draw as part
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

## Did eleven cases really pass?

<!-- example:partial-budget:2 -->

### Motivation

A warehouse wants to test eleven full crates, each holding a thousand items. Choosing an item count at random and discarding partial crates is an expensive way to get there.

### The property

For each complete crate, dividing by a thousand and multiplying back should preserve the count. Check the number of valid trials separately. This deliberately narrow range has just one eligible value.

### Implementation

Open [examples/quota.c](quota.c) after completing setup in the manual.

```c
#include "hegel.h"
#include <inttypes.h>
#include <stdio.h>

static bool pack(ah_case *tc, void *ctx) {
    (void)ctx;
    int items = ah_int(tc, 1, 1000);
    // Only full crates count toward the requested number of cases.
    if (items % 1000 != 0) return ah_reject(tc);
    return (items / 1000) * 1000 == items;
}

int main(void) {
    // Suppress the early warning so the runner can reach its rejection limit.
    ah_result result = ah_check_filtered(pack, NULL, 7, 11, true);
    uint64_t valid = result.cases - result.rejected;
    printf("accepted %" PRIu64 ", rejected %" PRIu64 "\n", valid, result.rejected);
    if (result.status != AH_PASS) return 1;
    return valid == 11 ? 0 : 2;
}
```

### Run it

```sh
make build/quota
./build/quota
```

Expect `accepted 2, rejected 659` and exit code 2. The property held twice. The program returns 2 because the requested eleven checks did not finish.

### Break it

Change the last argument to `ah_check_filtered` from `true` to `false`. Rebuild and rerun. The early health check stops the search at `accepted 0, rejected 50` with exit code 1. Restore `true`.

### Understand the result

Returning `ah_reject(tc)` discards an input without charging it against the eleven valid cases. Suppression turns off the early warning. A separate limit still stops the run when rejections exceed 458 plus 100 per accepted input. At two accepted inputs the limit is 658. The next rejection ends the search with `AH_PASS` because at least one valid trial ran.

### Explore further

Generate a number of full crates from one through ten, then multiply it by a thousand to obtain the item count. How many attempts does it take to get eleven valid cases now?
