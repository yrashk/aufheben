# C++ adaptation

<!-- manual:2 -->

A free event can have zero attendees. Check that rounding attendance up to whole tables seats everyone without reserving an extra table.

## Set up

Use a C++20 compiler with the zlib and GMP development packages, including `gmpxx`. On Debian install `g++`, `zlib1g-dev` and `libgmp-dev`. Start at the repository root.

```sh
cd implementations/cpp/adapted
mkdir -p build
```

## Write a property

Create `tables.cpp` beside the `include` directory.

```cpp
#include <hegel/hegel.h>
#include <cassert>
#include <iostream>

int main() {
    namespace gs = hegel::generators;
    hegel::test([](hegel::TestCase& tc) {
        // Zero guests tests whether the calculation allocates a needless table.
        int guests = tc.draw(gs::integers<int>({0, 100}));
        int tables = (guests + 7) / 8;
        assert(tables * 8 >= guests);
        assert(tables * 8 - guests < 8);
    }, {.test_cases = 100, .seed = 42});
    std::cout << "Seating passed\n";
}
```

The generator includes both endpoints. The first assertion checks capacity. The second catches wasted space, since eight spare seats mean a whole table could go.

## Run it

```sh
c++ -std=c++20 -ffp-contract=off -Iinclude tables.cpp -lz -lgmpxx -lgmp -o build/tables
build/tables
```

The program prints `Seating passed` after 100 cases. Leave assertions enabled.

## See it fail

Change `>=` to `>` and rerun both commands. An exact fit fails, even when zero guests need zero seats. Restore `>=` and rebuild.

## Try it yourself

Draw the table size from 2 through 12 with a second `tc.draw`. Replace 8 with the size and 7 with the size minus one.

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
        // The inclusive range spans both sides of a kilogram boundary.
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
