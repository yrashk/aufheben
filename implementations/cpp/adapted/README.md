# C++ frontend adaptation

## Check the lower endpoint

Use the adapted header to draw integers from 0 through 100. Both endpoints are
legal.

[Build the adapted headers](#build-the-adapted-headers)

```cpp
#include <hegel/hegel.h>
#include <cassert>

int main() {
    namespace gs = hegel::generators;
    hegel::test([](hegel::TestCase& tc) {
        auto n = tc.draw(gs::integers<int>({0, 100}));
        assert(n >= 0);
    }, {.test_cases = 32, .seed = 42});
}
```

### What to expect

Run with assertions enabled. Replace `>=` with `>` and the simplest draw,
zero, fails immediately.

---

## Build the adapted headers

**Native adaptation.** This frontend retains upstream headers and shares
the from-scratch frontend’s C++ engine. Neither links to Hegel’s Rust core.

Run `sh implementations/cpp/adapted/test.sh` from the repository root.
It builds 18 selected upstream tests with a standalone harness, checks
native combinators, shrinking and replay, then builds and probes
`implementations/cpp/build/adapted-worker`.

Use the [same compiler and libraries](../README.md) with
`-Iimplementations/cpp/adapted/include`. Select one include root per
program because both frontends define the same public names.

The worker exercises boolean, weighted, integer, dependent, affine and
float programs, plus tuples of scalar generators, constants and samples. For integer bounds
outside signed or unsigned 64-bit ranges, the worker draws through
`gs::big_integers(lo,hi)`. This local extension accepts GMP `mpz_class`
values. The [dependent integer example](../README.md#dependent-integers)
uses this extension for all three draws. Both C++ paths use the same underlying
reducer and encoder.
The public API also includes compose, map, flat_map, filter, one_of,
sampled_from and deferred. Reflection, full pretty printing, label reporting,
and upstream test framework integration
remain outside this subset. See [source changes and attribution](../NATIVE.md#cpp-adapted).

## Collections and failure replay

The adapted [collection generators](include/hegel/generators/collections.h)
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

The [public API test](test.cpp) checks 69 calls, a minimum of `[7]`
and the recorded blob. Raising the threshold to eight makes replay pass
the property. The runner then reports that the failure did not reproduce.

The shared reducer also handles vectors with three or more required
elements. The [native test](test.cpp) draws three or four integers in
0…2 and fails when their sum reaches one. It checks 58 callbacks, the
final vector `[0, 0, 1]`, replay of the oracle blob and rejection of the
stale blob after raising the threshold. See the [saved list checks](../../../properties/README.md#checking-the-saved-list-regressions).

After building, run `implementations/cpp/build/adapted-worker fixtures`
from the repository root for standalone verification. It compares full
traces and independently replays the failures. All frozen programs must run.
Unknown generators fail verification.

The [collection campaign](../../../properties/README.md#precision-in-unique-collections)
uses signed 64-bit integer elements and a wider sum. The portable worker
exercises vector and set generation, uniqueness, sum failures, filtering,
flat maps, permutations, subsequences and finite dictionaries. Local tests cover additional
public APIs including maps and arrays. The two C++ paths share their engine.

## Nested generators

The [nested alias property](../../../properties/README.md#nested-alias-paths)
checks that equal outputs preserve distinct choice paths. For example,
each element below is seven, but each alternative consumes different choices.

```cpp
namespace gs = hegel::generators;
auto alias = gs::one_of<int>({gs::just(7), gs::integers<int>({7, 7}),
                              gs::sampled_from(std::vector<int>{7, 7})});
auto rows = gs::vectors(gs::tuples(alias, alias), {1, 4});
```

This covers finite nesting. Recursive generators and arbitrary user-defined
failure predicates over nested values remain outside the worker protocol.

## Maps with finite keys

```cpp
namespace gs = hegel::generators;
auto flags = gs::maps(std::vector<std::string>{"a/b", "b"}, gs::booleans(), {1, 2});
```

This native overload takes a vector of distinct keys. It draws from
the remaining positions, stopping immediately when the keys run out.
An upper size limit above the number of keys is capped. Duplicate keys
and impossible lower bounds raise `std::invalid_argument`. Passing a
generator for keys keeps the existing retry behavior. The
[comparison](../../../properties/README.md#clojure-vectors-and-finite-maps)
uses string keys and Boolean values.

### Replay after changing a vector predicate

The adapted worker uses the same [ordered vector passes](../README.md#ordering-vector-reductions-and-replaying-a-repaired-predicate)
as the other C++ frontend. It observes the actual call through the
adapted generator when a raised sum threshold makes a previously
failing list pass. The worker returns the passing verdict, choices and
consumed prefix. Public `hegel::test` still reports a stale failure.

## Recursive generators

`gs::recursive(leaf, branch, {.max_depth=2, .max_leaves=11})` passes
a child generator to the branch factory. Both arms must produce the
same type. The [native test](test.cpp) sums two child values and
replays a discarded first leaf. The [worker](worker.cpp) retains the
whole tree and projects each tuple to JSON without a mapping span.

## Text, binary and identifiers

The adapted handles expose `text`, `characters`, `binary`, `ip_addresses`
and `uuids`. Strings are UTF-8 and binary values are byte vectors.
The worker converts IPv6 and UUID strings to the portable hexadecimal
format. A network prefix restricts an IPv4 draw to the corresponding
integer interval. A nil UUID option adds a weighted Boolean decision.
The [unshrunk replay probes](../README.md#address-replay) check the
same callback with a recorded tape and with its last field removed.

## Counted sequences

The adapted `TestCase` forwards the [counted draw extension](../README.md#counted-sequences)
to the same native C++ engine as the independent frontend. The callback
uses the adapted case for generation, shrinking and replay. The method
is an Aufheben addition. Its [tests](../test_counted.h) run through
both public facades.

### Why does changing the maximum break replay?

Try the recording `AXicY2YAAi5GIMEEoRghlCIAAlUASQ==`. It holds a count
of two followed by the values 1 and 33. Replay can use a maximum above
the generation limit because the recording already supplies the count.

Use `tc.draw_counted(66, true)` in the adapted callback to get
`{1, 33}`. The [same example](../test_counted.h) runs against both APIs.

Lower the maximum to 65 and the two elements can each use at most
`floor(65 / 2) = 32`. Replay rejects 33. It never rounds the value down.

The [long recording example](../README.md#can-a-long-recording-round-trip-unchanged)
also runs through this frontend. It checks every reading and all the
encoded bytes for a sequence of 1,024 readings.

## Child streams

`TestCase::branch()` returns a callback-scoped facade over an independent
native child. It shares the [C++ engine and tests](../NATIVE.md#child-streams).
Use `auto&& child = tc.branch();` with either frontend. See the
[guide](../README.md#child-streams) for the supported shrink shapes and
how to repeat the comparisons.

### Open floating-point endpoints

In a float program, `lo_open` and `hi_open` exclude their respective
bounds. Both default to false. The worker steps inward at the requested
width before deriving the minimum nonzero magnitude. This example
leaves a single value, the smallest positive binary32 subnormal.

```json
{"seed":1,"budget":1,"program":{"kind":"float","width":32,"lo":-0.0,"lo_open":true,"hi":2.802596928649634e-45,"hi_open":true}}
```
