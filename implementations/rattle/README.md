# Rattle

<!-- manual:2 -->

Generate signed numbers and test an inclusive interval in Rattle’s executable test
dialect.

## Set up

Use x86-64 Linux with AVX2, Bazelisk and a built Rattle toolchain. Set `RATTLE` to
the absolute directory containing `build/rattle`. Start at the repository root.

```sh
cd implementations/rattle
```

## Write a property

Open [src/tests.rs](src/tests.rs) and find `negative_draws`.

```rust
#[test]
fn negative_draws() {
    // The callback sees only negative values, including the upper bound of minus one.
    let failure = stream::check_integer(0, 32, -100, -1, |x| x <= -1).unwrap();
    assert_eq!(failure, None);
}
```

The callback returns true if the draw satisfies the bound. The runner checks
up to 32 cases. A passing run returns `Ok(None)`. On failure you get a pair
containing the original input and the simpler witness.

## Run it

```sh
bazel test --define=checked=off --override_module=rattle="$RATTLE" //:aufheben_test
```

The test target passes.

## See it fail

Change `x <= -1` to `x < -1` and run again. The first draw is −1, the valid endpoint
nearest zero. Restore the inclusive check.

## Try it yourself

Change the budget to one. A single trial draws from the seeded stream
immediately.

## Test a function

Find `legal_positions` in the same file. The function `cap_offset` should leave every
legal position unchanged.

```rust
#[test]
fn legal_positions() {
    // A false verdict lets the runner try smaller inputs with the same callback.
    let failure = stream::check_integer(0, 32, 0, 9, |x| {
        cap_offset(x as u32, 9) == x as u32
    }).unwrap();
    assert_eq!(failure, None);
}
```

```sh
bazel test --define=checked=off --override_module=rattle="$RATTLE" //:aufheben_test
```

Expect a passing target. Compare with `x + 1` instead and the first position, zero,
breaks the rule.

## What could still pass?

An identity function preserves every legal position. Generate offsets above nine as well. They must all map to nine. This is the other branch of the contract on `cap_offset`.

## Repeat a failure

Keep seed zero and 32 trials to repeat the search. For a more interesting
failure, try `stream::check_integer(0, 1, -100, -1, |x| x > -7)`. The
single random draw is −22. Bisection toward −1 finds −7. Save that value
as a regression. The runner checks the final witness again and reports
an error if the failure disappears.

A passing midpoint can hide another failing interval. For a predicate with
disconnected failures, the returned witness need not be the closest to zero.
