# C

<!-- manual:2 -->

An eight-column display numbers its columns from zero. Does mirroring a
pixel keep it on the display? Check the destination before using it as an
array index.

## Set up

Use GCC or Clang with C11 and 128-bit integer support, Make and zlib
development headers (1.2.9 or newer). Start at the repository root.

```sh
cd implementations/c
```

## Write a property

Open [examples/mirror.c](examples/mirror.c). Make a copy before experimenting.

```c
#include "hegel.h"
#include <stdio.h>

static bool mirror(ah_case *tc, void *ctx) {
    (void)ctx;
    // Borrow the case only for this invocation of the callback.
    int i = ah_int(tc, 0, 7);
    int j = 7 - i;
    return 0 <= j && j < 8;
}

int main(void) {
    ah_result result = ah_check(mirror, NULL, 42, 100);
    if (result.status == AH_FAIL) puts(result.blob);
    return result.status;
}
```

`ah_int` includes both endpoints. Return false to report a bad column.
The runner can call the property again while simplifying the input.
The case pointer is valid only inside the callback.

## Run it

```sh
make build/mirror
./build/mirror
```

After compilation, the program exits silently with status zero if all 100
cases pass. Status one signals a counterexample. Status two signals an
invalid run, for instance a reversed range.

## See it fail

Replace `7 - i` with `8 - i` and repeat both commands. The program prints
`AAEAAAAACgEAAAAA`, the recording for column zero. Its reflection would
be column eight, one past the display. Restore the seven.

## Try it yourself

Narrow the domain to columns one through seven. Predict whether the
broken formula still fails the bounds check. What does it do to column
seven?

For a floating-point coordinate, try `ah_float(tc, 32, -1.0, 1.0)`.
The width must be 32 or 64. Both endpoints are inclusive and must be
exactly representable at that width. Use `-INFINITY` or `INFINITY`
from `<math.h>` for an unbounded side. The callback receives a
`double`. At width 32 the value has already been rounded.

Try `ah_float(tc, 32, 0.0, 1.0)` with a property that fails for
positive values up to and including 0.5. With seed 0 and two cases,
the runner reduces the failure to 0.5. A simpler float can be larger
than the first value that failed.

**API gap** Float reduction requires a single finite choice with raw magnitude below 2⁵³.
Other float failures keep their first recording. Save `result.blob` and use `ah_replay` with the same
draw order to check the corrected property.

To draw several indices, declare `int64_t indices[4];` and use
`unsigned n = ah_int_list(tc, 1, 4, 0, 7, indices);` inside your callback.
Read the first `n` entries. Lists can hold up to 64 elements. Variable lengths use a separate
allowance of 65 continuation markers per case.

For nonnegative values through `UINT64_MAX`, use `ah_uint(tc, 0, UINT64_MAX)`
or pass a `uint64_t` array to `ah_uint_list`. Keep both bounds unsigned.

Use `ah_int128(tc, lo, hi)` for signed 128-bit endpoints. It returns a
`__int128` value. For a narrow interval the runner shrinks the
distance from the endpoint closest to zero, even if the endpoints
themselves need more than 64 bits. Wider intervals outside the 64-bit
domain use bisection toward zero.
When the compiler defines `__BITINT_MAXWIDTH__` as at least 192,
`ah_int192(tc, lo, hi)` accepts signed 192-bit bounds of type `ah_i192`.
Cast before shifting, as in `(ah_i192)1 << 127`, to keep the high bit.

## Test a function

A page holds ten rows. Whatever rounding rule [examples/pages.c](examples/pages.c) uses,
the resulting pages must hold every row. The callback writes the latest
input to storage owned by the caller so the program can print the final
counterexample.

```c
#include "hegel.h"
#include <stdio.h>

static int pages(int rows) {
    return (rows + 9) / 10;
}

static bool fits(ah_case *tc, void *ctx) {
    // Draw inside the callback so replay supplies the original row count.
    int rows = ah_int(tc, 0, 200);
    *(int *)ctx = rows;
    return 10 * pages(rows) >= rows;
}

int main(int argc, char **argv) {
    int rows = 0;
    ah_result result = argc == 2
        ? ah_replay(fits, &rows, argv[1])
        : ah_check(fits, &rows, 42, 100);
    if (result.status == AH_FAIL)
        printf("rows=%d pages=%d %s\n", rows, pages(rows), result.blob);
    if (result.status == AH_INVALID) puts("invalid recording or draw");
    return result.status;
}
```

```sh
make build/pages
./build/pages
```

Expect a silent exit. Replace `(rows + 9) / 10` with `rows / 10` and
rebuild. Truncating the quotient allocates zero pages for a single row.
The runner reports `rows=1 pages=0 AAEAAAAACgEAAAAB`.

## What could still pass?

Allocating twenty pages for every input satisfies this check throughout
the sampled domain. Also require `pages(rows) == 0` for zero rows and
`10 * (pages(rows) - 1) < rows` for positive inputs. That tests whether
one page could have been saved.

## Repeat a failure

Run `./build/pages AAEAAAAACgEAAAAB` to replay just the single row.
Restore the rounding term, run `make build/pages`, then repeat that
command with the recording. A quiet exit means the saved input now fits.
Run without the argument to test all 100 cases again.
