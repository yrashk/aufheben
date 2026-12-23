# Rattle

<!-- manual:1 -->

Generate signed numbers and test an inclusive interval in Rattle’s executable test
dialect.

## Set up

Use x86-64 Linux with AVX2, Bazelisk and a built Rattle toolchain. Set `RATTLE` to
the absolute directory containing `build/rattle`. Start at the repository root.

```sh
cd implementations/rattle
```

## Write a property

Append this test to `src/tests.rs`, which already imports `Runner`.

```rust
#[test]
fn negative_draws() {
    let mut runner = Runner::new(0, 32);
    for _ in 0..32 {
        let x = runner.next_case().integer(-100, -1).unwrap();
        assert!(-100 <= x && x <= -1);
    }
}
```

Each call to `next_case` starts a new draw. The explicit loop supplies the trial
count because this interface has no high-level callback runner.

## Run it

```sh
bazel test --define=checked=off --override_module=rattle="$RATTLE" //:aufheben_test
```

The test target passes.

## See it fail

Change `x <= -1` to `x < -1` and run again. The first draw is −1, the valid endpoint
nearest zero. Restore the inclusive check.

## Try it yourself

Change the budget and loop length to one. A single trial draws from the seeded stream
immediately.

## Test a function

Append a second test in the same file. The function `cap_offset` should leave every
legal position unchanged.

```rust
#[test]
fn legal_positions() {
    let mut runner = Runner::new(0, 32);
    for _ in 0..32 {
        let x = runner.next_case().integer(0, 9).unwrap() as u32;
        assert_eq!(cap_offset(x, 9), x);
    }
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

Keep seed zero and the 32-case budget. Rerun the same target after the edit. This
loop stops at the assertion and does not automatically shrink the failure. Restore
the comparison with `x`.

**API gap** This test needs an explicit loop. A callback runner with automatic shrinking is missing.
