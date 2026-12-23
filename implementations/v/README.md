# V

<!-- manual:2 -->

A clock can display exactly zero seconds. Check that the seconds field stays within its range when you split a duration into minutes and seconds.

## Set up

Use V 0.5.3 with its bundled TCC on x86-64 Linux. The `hegel` module lives in this directory. Start at the repository root.

```sh
cd implementations/v
v version
```

## Write a property

Create `clock_test.v`.

```v
module main

import hegel

fn valid_seconds(x i64) hegel.Verdict {
    seconds := x % 60
    return if seconds >= 0 && seconds < 60 { .pass } else { .fail }
}

fn test_clock() ! {
    g := hegel.Integers{low: 0, high: 3600}
    // Pass the predicate itself so the runner can call it for every trial.
    r := g.check(hegel.Settings{seed: 7, budget: 64}, valid_seconds)!
    assert r.status == .pass
}
```

The generator supplies a duration in seconds. The callback returns a verdict for each example. The outer V assertion checks the outcome of the whole run.

## Run it

```sh
v -cc tcc test clock_test.v
```

V prints `1 passed` for the test file.

## See it fail

Change `seconds >= 0` to `seconds > 0` and rerun. Zero seconds now fails, as does any complete minute. Restore `>=` to include those boundaries.

## Try it yourself

Return `.reject` for `x < 60` before computing the remainder. This focuses the test on durations of a minute or longer.

## Test a function

Create `fare_test.v`. Each started hour of parking costs three dollars. Check that the fee covers the stay and charges for less than one extra hour.

```v
module main

import hegel

fn fare(minutes i64) i64 {
    return 3 * ((minutes + 59) / 60)
}

fn covers_stay(minutes i64) hegel.Verdict {
    paid := fare(minutes) / 3 * 60
    return if paid >= minutes && paid - minutes < 60 { .pass } else { .fail }
}

fn test_fare() ! {
    g := hegel.Integers{low: 1, high: 240}
    // The returned report keeps the failing draws for inspection.
    r := g.check(hegel.Settings{seed: 17, budget: 64}, covers_stay)!
    if r.status == .fail {
        event := g.replay(r.blob, covers_stay)!
        println(event.draws)
    }
    assert r.status == .pass
}
```

```sh
v -cc tcc test fare_test.v
```

Expect `1 passed`. Remove `+ 59` and rerun. One minute now costs nothing. Restore the rounding term to fix the function.

## What could still pass?

Billing for one uninterrupted stay leaves a policy question open. For two separate half-hour stays, should the customer pay once or twice? Test the decision where the application groups stays.

## Repeat a failure

The failing branch replays the reduced example and prints its draws before the assertion fails. `replay` requires a compatible integer generator and a failing verdict. Use `g.inspect(r.blob, covers_stay)!` to inspect an example even if it now passes.
