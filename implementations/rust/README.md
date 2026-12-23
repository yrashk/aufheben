# Rust

<!-- manual:2 -->

A booking can start and end on the same day. Generate the two dates together so every example represents a valid stay.

## Set up

Use Rust 1.86 or newer with Cargo. Cargo downloads the locked dependencies on the first run. Start at the repository root.

```sh
cd implementations/rust
cargo fetch --locked
```

## Write a property

Create `tests/booking.rs`.

```rust
use hegel::{TestCase, generators as gs};

#[hegel::test]
fn booking(tc: TestCase) {
    let start = tc.draw(gs::integers::<i32>().min_value(0).max_value(30));
    // Generate the end relative to the start to avoid invalid bookings.
    let end = tc.draw(gs::integers::<i32>().min_value(start).max_value(30));
    assert!(end - start >= 0);
}
```

The second draw takes its inclusive lower bound from the first. The assertion checks that the stay never has a negative duration.

## Run it

```sh
cargo test --locked --test booking
```

Cargo prints `test booking ... ok` and `1 passed`.

## See it fail

Change `>= 0` to `> 0` and rerun the command. Starting and ending on day zero gives a duration of zero. Restore `>= 0` to allow same-day bookings.

## Try it yourself

Draw a third day between `start` and `end`. Check that splitting the stay at that day preserves its total duration.

## Test a function

Create `tests/postage.rs`. A stamp covers up to 100 grams. Test a rounding function by checking the weight against two consecutive postage limits.

```rust
use hegel::{Hegel, Settings, generators as gs};

fn stamps(grams: u32) -> u32 {
    grams.div_ceil(100)
}

#[test]
fn postage() {
    Hegel::new(|tc| {
        // Start at one so the one-fewer-stamp check cannot underflow.
        let grams = tc.draw(gs::integers::<u32>().min_value(1).max_value(500));
        let n = stamps(grams);
        assert!(grams <= n * 100 && (n - 1) * 100 < grams, "{grams} g");
    })
    .settings(Settings::new().seed(Some(17)).test_cases(64))
    .run();
}
```

```sh
cargo test --locked --test postage
```

Expect `test postage ... ok`. Replace `grams.div_ceil(100)` with `grams / 100` and rerun. A one-gram letter now gets zero stamps. Restore `div_ceil` after trying the failure.

## What could still pass?

The test covers a single letter. Combining two letters before calculating postage can change the price. Try two one-gram letters and compare the combined charge with the sum of the separate charges.

## Repeat a failure

Repeat `cargo test --locked --test postage` with the mistake still present. Seed 17 and 64 cases pin the run. Use `Hegel::new` for this control because `#[hegel::test]` takes no settings arguments. To capture one input, include `tc.failure_blob()` in the assertion message and pass that string to `.reproduce_failure("…")` before `.run()`. Replay depends on the same draws and bounds.
