# More examples

## Collections and failure replay

The adapted [collection generators](../include/hegel/generators/collections.h)
include vectors, sets, maps, arrays, tuples, permutations, subsequences
and samples. For example, this property fails on a vector whose sum
reaches seven.

```cpp
namespace gs = hegel::generators;
hegel::test([](hegel::TestCase& tc) {
    auto xs = tc.draw(gs::vectors(gs::integers<int>({0, 9}), {0, 6}));
    if (std::accumulate(xs.begin(), xs.end(), 0) >= 7)
        throw std::runtime_error("sum reached seven");
}, {.test_cases = 32, .seed = 42});
```

The [public API test](../test.cpp) checks 69 calls, a minimum of `[7]`
and the recorded blob. Raising the threshold to eight makes replay pass
the property. The runner then reports that the failure did not reproduce.

## Counted sequences

The adapted `TestCase` forwards the [counted draw extension](../../MAINTENANCE.md#counted-sequences)
to the same native C++ engine as the independent frontend. The callback
uses the adapted case for generation, shrinking and replay. The method
is an Aufheben addition. Its [tests](../../test_counted.h) run through
both public facades.

### Why does changing the maximum break replay?

Try the recording `AXicY2YAAi5GIMEEoRghlCIAAlUASQ==`. It holds a count
of two followed by the values 1 and 33. Replay can use a maximum above
the generation limit because the recording already supplies the count.

Use `tc.draw_counted(66, true)` in the adapted callback to get
`{1, 33}`. The [same example](../../test_counted.h) runs against both APIs.

Lower the maximum to 65 and the two elements can each use at most
`floor(65 / 2) = 32`. Replay rejects 33. It never rounds the value down.

The [long recording example](../../MAINTENANCE.md#can-a-long-recording-round-trip-unchanged)
also runs through this frontend. It checks every reading and all the
encoded bytes for a sequence of 1,024 readings.
