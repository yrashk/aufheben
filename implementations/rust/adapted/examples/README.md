# More examples

## Public float generators

The [adapted builder](../src/generators/numeric.rs) supports `f32` and
`f64`, inclusive and exclusive bounds, and separate controls for NaN,
infinity and subnormal values. For example, this generates the smallest
positive binary32 value.

```rust
use hegel::{Hegel, generators as gs};

Hegel::new(|tc| {
    let g = gs::floats::<f32>()
        .min_value_exclusive(0.0)
        .max_value_exclusive(f32::from_bits(2));
    assert_eq!(tc.draw(g), f32::from_bits(1));
}).run();
```

The [retained float tests](../tests/numbers/test_floats.rs) exercise the
public builder with bounds drawn during each test. The [local tests](../tests/native.rs)
also inspect the effective bounds, reject empty domains and change the
predicate after replay. On rustc 1.100.1 the adaptation passed 24 upstream
float tests, 12 upstream integer tests, 24 other tests and three doctests.

The portable worker calls [the shared engine](../../MAINTENANCE.md#floating-point-draws)
directly with `tc.float(width, lo, hi)`. That path returns a widened
value and retains binary64 NaN payloads. The typed builder returns an
actual `f32` or `f64`. A typed `f32` cannot retain every binary64 NaN
payload. The original choice stays on the tape. General float shrinking
and upstream printing support remain open.

### Open floating-point endpoints

In a float program, `lo_open` and `hi_open` exclude their respective
bounds. Both default to false. The worker steps inward at the requested
width before deriving the minimum nonzero magnitude. This example
leaves a single value, the smallest positive binary32 subnormal.

```json
{"seed":1,"budget":1,"program":{"kind":"float","width":32,"lo":-0.0,"lo_open":true,"hi":2.802596928649634e-45,"hi_open":true}}
```
