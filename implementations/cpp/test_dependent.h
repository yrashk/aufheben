#pragma once
#include <cassert>

// Exercise both frontends with an interval whose offsets fit in seven
// bits but whose endpoints are outside the signed 128-bit domain.
inline void test_big_dependent() {
    namespace gs = hegel::generators;
    const mpz_class base = mpz_class(1) << 130;
    auto endpoints = gs::big_integers(base, base + 127);
    unsigned calls = 0;
    hegel::test([&](hegel::TestCase& tc) {
        mpz_class a = tc.draw(endpoints);
        mpz_class b = tc.draw(endpoints);
        mpz_class c = tc.draw(gs::big_integers(std::min(a,b), std::max(a,b)));
        assert(std::min(a,b) <= c && c <= std::max(a,b));
        ++calls;
        if (calls == 10) assert(a == base+66 && b == base+14 && c == base+52);
        if (calls == 11) assert(a == base+14 && b == a && c == a);
        if (calls == 12) assert(a == base+66 && b == a && c == a);
    }, {.test_cases=12, .seed=0});
    assert(calls == 12);
}
