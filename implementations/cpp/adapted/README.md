# C++ frontend adaptation

Run `sh implementations/cpp/adapted/test.sh` from the repository root.
It builds 12 selected upstream tests with a standalone harness, checks
native combinators, shrinking and replay, then builds and probes
`implementations/cpp/build/adapted-worker`.

Use the [same compiler and libraries](../README.md) with
`-Iimplementations/cpp/adapted/include`. Select one include root per
program because both frontends define the same public names.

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

The worker exercises boolean, weighted, integer, dependent, affine and
float programs, plus tuples of scalar generators, constants and samples. For integer bounds
outside signed or unsigned 64-bit ranges, the worker draws through
`gs::big_integers(lo,hi)`. This local extension accepts GMP `mpz_class`
values. Both C++ paths use the same underlying reducer and encoder.
The public API also includes compose, map, flat_map, filter, one_of,
sampled_from and deferred. Reflection, full pretty printing, label reporting,
collections, recursive generators and upstream test framework integration
remain outside this subset. See [source changes and attribution](../NATIVE.md#cpp-adapted).
