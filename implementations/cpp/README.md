# Native C++20 subset

Include hegel/hegel.h from include/ and compile with C++20 and
`-ffp-contract=off`. The header uses the standard library. API names
follow the [MIT frontend](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/cpp)
([notice](LICENSE.hegel)). The [original baseline](../../baselines/reports/cpp.json)
runs separately with its Rust backend.

```cpp
#include <hegel/hegel.h>
#include <cassert>
int main() {
    hegel::test([](hegel::TestCase& tc) {
        assert(tc.draw(hegel::generators::weighted_booleans(1.0)));
    }, {.test_cases = 32, .seed = 42});
}
```

Run `./test.sh` here. The native test generates Boolean programs, checks
monotonicity under common seeds, reproduces a real failure and rejects bad
tapes. Only the verifier needs nlohmann/json 3.12.0. The script downloads
and checks its digest or reads json.hpp from JSON_DIR.

From properties in the pinned oracle environment run

```sh
worker=../implementations/cpp/build/check
python recheck.py reports/probability-neighbors.json reports/fsharp-all.json --family boolean --family weighted --family probability-neighbors --family probability-edges --worker "$worker"
python differential.py --family boolean --family weighted --family probability-neighbors --family probability-edges --family probability-mantissa --cases 64 --vary-budget --out /tmp/booleans.json --worker "$worker"
```

GCC 14.2.0 on Linux x64 matched 144 historical inputs and
[320 fresh programs](../../properties/reports/cpp-booleans.json).
The checked trace scope is one Boolean draw per passing callback.
The test function propagates the first exception and can replay one raw
Boolean tape. Mutation, general shrinking, compressed tapes, assumptions,
databases, profiles and the upstream test suite remain open.
