# C++

<!-- manual:2 -->

A timer splits total seconds into minutes and leftover seconds. Check that putting the pieces back together always returns the original duration.

## Set up

Use a C++20 compiler and the development packages for zlib and GMP, including `gmpxx`. On Debian these are `g++`, `zlib1g-dev` and `libgmp-dev`. Start at the repository root.

```sh
cd implementations/cpp
mkdir -p build
```

## Write a property

Create `timer.cpp`.

```cpp
#include <hegel/hegel.h>
#include <cassert>
#include <iostream>

int main() {
    namespace gs = hegel::generators;
    hegel::test([](hegel::TestCase& tc) {
        // Include a complete hour to exercise the rollover.
        int seconds = tc.draw(gs::integers<int>({0, 3600}));
        int minutes = seconds / 60;
        int rest = seconds % 60;
        assert(minutes * 60 + rest == seconds);
    }, {.test_cases = 100, .seed = 42});
    std::cout << "Timer passed\n";
}
```

Each call draws a duration from zero through one hour. Integer division discards the fractional minute, so the assertion adds the remainder back.

## Run it

```sh
c++ -std=c++20 -ffp-contract=off -Iinclude timer.cpp -lz -lgmpxx -lgmp -o build/timer
build/timer
```

After 100 cases the program prints `Timer passed`. Keep assertions enabled for this example.

## See it fail

Remove `+ rest` and rerun both commands. The assertion fails on durations that include a partial minute. For example, 61 seconds would come back as 60. Restore `+ rest` and rebuild.

## Try it yourself

Add `assert(0 <= rest && rest < 60);` to check that the seconds field fits on a clock.

## Test a function

Create `shipping.cpp`. A warehouse charges for each started kilogram. Check that the charge covers the entire parcel and that a lighter bill would fall short.

```cpp
#include <hegel/hegel.h>
#include <cassert>
#include <iostream>

int billed_kilos(int grams) {
    return (grams + 999) / 1000;
}

int main() {
    namespace gs = hegel::generators;
    hegel::test([](hegel::TestCase& tc) {
        // Start at one because the lower bound assumes a nonempty parcel.
        int grams = tc.draw(gs::integers<int>({1, 5000}));
        int kg = billed_kilos(grams);
        assert((kg - 1) * 1000 < grams && grams <= kg * 1000);
    }, {.test_cases = 64, .seed = 17});
    std::cout << "Shipping passed\n";
}
```

```sh
c++ -std=c++20 -ffp-contract=off -Iinclude shipping.cpp -lz -lgmpxx -lgmp -o build/shipping
build/shipping
```

Expect `Shipping passed`. Remove `+ 999` and rebuild. One gram now costs zero kilograms, so the assertion fails. Restore the rounding term.

## What could still pass?

The weight is already in grams. A caller that supplies kilograms would still pass every test here. At the unit boundary, compare a shipment of 1.001 kg with one of 1001 g. Both should incur two units of postage.

## Repeat a failure

With the bug in place, run `build/shipping` again. Seed 17 and the 64-case budget repeat the same draws. To see the input, add `std::cerr << grams << "\n";` before the assertion and rebuild. A failed C++ `assert` aborts the process before the runner can shrink the input or return replay data.
