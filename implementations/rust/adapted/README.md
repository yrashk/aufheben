# Rust adaptation

<!-- manual:2 -->

Build a generator for a pair of page numbers. A one-page selection is valid, so the inclusive length should always be at least one.

## Set up

Use Rust 1.86 or newer and Cargo. Fetch the locked dependencies before writing the test. Start at the repository root.

```sh
cd implementations/rust/adapted
cargo fetch --locked
```

## Write a property

Create `tests/pages.rs`.

```rust
use hegel::{TestCase, generators as gs, generators::Generator};

#[hegel::test]
fn pages(tc: TestCase) {
    let span = gs::integers::<i16>().min_value(1).max_value(50)
        .flat_map(|first| {
            gs::integers::<i16>().min_value(first).max_value(50)
                .map(move |last| (first, last))
        });
    // Drawing the composed generator keeps the page endpoints related.
    let (first, last) = tc.draw(span);
    assert!(last - first + 1 >= 1);
}
```

`flat_map` uses the first page to set the lower bound for the last. The inner `map` keeps both values together so the test can draw the selection in one call.

## Run it

```sh
cargo test --locked --test pages
```

Cargo prints `test pages ... ok` and `1 passed`.

## See it fail

Delete `+ 1` and run the test again. Selecting page 1 through page 1 now gives zero pages. Restore the extra one to include the first page.

## Try it yourself

Generate a copy count from 1 through 5. Multiply the inclusive length by the copy count and check that the print job never exceeds 250 sheets.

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
        // The minimum of one makes the one-fewer-stamp check meaningful.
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
