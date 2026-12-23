# Blood

<!-- manual:2 -->

Even numbers have a factor of two. When you square one, does the result always have a
factor of four?

## Set up

Use Blood 0.0.19. Start at the repository root.

```sh
cd implementations/blood
```

## Write a property

Open [examples/example.blood](examples/example.blood) and start with its first test.

```blood
namespace hegel

test "the square of an even integer is divisible by four" {
    let integers = Integers { low: -255, high: 255 }
    let result = integers.check(Settings { seed: 42, budget: 128 }) { x =>
        // Reject odd inputs before testing the claim about even numbers.
        if x%2 != 0 { Verdict.Reject }
        else if (x*x)%4 == 0 { Verdict.Pass }
        else { Verdict.Fail }
    }
    let .Some(report) = result else {
        assert false
        return
    }
    assert report.status == .Pass
}
```

Reject skips odd numbers. For an even draw, the callback returns a verdict. The last
assertion checks that the run passed after 128 accepted cases.

## Run it

```sh
blood test -k square
```

Both square tests pass. The second deliberately catches a false claim.

## See it fail

In the first test change `%4` to `%8` and run again. Two squared is four, which
leaves a remainder of four. Restore `%4`.

## Try it yourself

Generate only even numbers by doubling each input. Can you remove the rejection
branch?

## Test a function

In the same file, read the next function and its test. This time pass a named
predicate to `check` and ask for a counterexample.

```blood
fn divisible_by_eight(x: i64) -> Verdict {
    if x%2 != 0 { return .Reject }
    if (x*x)%8 == 0 { return .Pass }
    .Fail
}

test "shrink and replay a square counterexample" {
    let integers = Integers { low: 0, high: 255 }
    let result = integers.check(Settings { seed: 42, budget: 128 }, divisible_by_eight)
    let .Some(report) = result else {
        assert false
        return
    }
    assert report.status == .Fail
    let last = report.trace[report.trace.len()-1]
    assert last.phase == .Final && last.draw == 2
    assert integers.replay(report.blob, divisible_by_eight).is_some()
    // Use the same recording to check whether the correction removes the failure.
    let repaired = integers.replay(report.blob) { x =>
        if (x*x)%4 == 0 { Verdict.Pass } else { Verdict.Fail }
    }
    assert repaired.is_none()
}
```

```sh
blood test -k square
```

The second test passes because the runner found the expected failure and reduced it
to two. Changing the expected draw to four breaks that assertion.

## What could still pass?

Divisibility by four alone accepts a function that always returns zero. If you factor out squaring, also check that consecutive squares differ by twice the smaller input plus one. Keep the bounds small enough for both products.

## Repeat a failure

The call to `integers.replay` feeds the recorded choices back to the predicate. The
old rule still fails on two. The corrected rule accepts the same input, so the second
replay returns no failure.
