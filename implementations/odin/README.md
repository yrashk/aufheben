# Odin

<!-- manual:2 -->

How far can a player move in one turn? Draw a legal distance and check that the move
stays within the board.

## Set up

Use Odin with its standard testing package, a C linker and zlib. Start at the
repository root.

```sh
cd implementations/odin
mkdir -p moves
```

## Write a property

Create `moves/move_test.odin`. The import reaches the package beside `moves`.

```odin
package example

import "core:testing"
import "../hegel"

@(test)
bounded :: proc(t: ^testing.T) {
    hegel.test(t, proc(tc: ^hegel.Test_Case) {
        // Both endpoints belong to the range recorded as n.
        n := hegel.draw(tc, hegel.integers(u64, 1, 100), "n")
        hegel.expect(tc, n <= 100)
    }, {seed = 42, test_cases = 32})
}
```

Both endpoints count. The label `"n"` identifies the distance in a failing case. The
expectation runs once per generated move.

## Run it

```sh
odin test moves
```

The test runner reports that `bounded` passed.

## See it fail

Replace `n <= 100` with `n < 1` and rerun the test. Even the shortest move, one
square, breaks it. Restore the upper bound.

## Try it yourself

Start the interval at zero to allow a turn without moving. What other rule would you
need if a player must move?

## Test a function

A player might move more than once. Replace the file with a function that keeps a
player on the last square when a move would take them past it.

```odin
package example

import "core:testing"
import "../hegel"

advance :: proc(pos, step: u64) -> u64 {
    return min(pos + step, 100)
}

@(test)
finish :: proc(t: ^testing.T) {
    hegel.test(t, proc(tc: ^hegel.Test_Case) {
        // Start at one so every step would cross the finish without a cap.
        step := hegel.draw(tc, hegel.integers(u64, 1, 10), "step")
        hegel.expect(tc, advance(100, step) == 100)
    }, {seed = 42, test_cases = 32})
}
```

```sh
odin test moves
```

The test passes. Remove the cap and the first step takes the player to 101. Put the
cap back to fix it.

## What could still pass?

An implementation that always returns 100 passes this test. Draw a starting position as well. When the step fits, require the final position to equal the start plus the step.

## Repeat a failure

With the cap removed, replace `{seed = 42, test_cases = 32}` in `finish`
with `{reproduce = "AAEAAAAACgEAAAAB"}`. Run `odin test moves`. The recording
selects a step of one, so the player lands on 101. Restore the cap and this
case passes. Restore the original settings to check other steps too.

For your own property, use `run` and copy the failure blob into
`Settings.reproduce` before freeing the original result.
