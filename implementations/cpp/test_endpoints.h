#pragma once
#include <cassert>
#include <bit>
#include <cstdint>

inline void test_endpoints() {
    struct Matched {};
    auto check = [](const char* tape, float high, float expected) {
        hegel::generators::FloatsParams<float> bounds{};
        bounds.max_value = high;
        for (bool invert : {false, true}) {
            bool called = false;
            try {
                hegel::test([&](hegel::TestCase& tc) {
                    float x = tc.draw(hegel::generators::floats<float>(bounds));
                    called = true;
                    if ((std::bit_cast<uint32_t>(x) == std::bit_cast<uint32_t>(expected)) != invert)
                        throw Matched{};
                }, {}, {tape});
                assert(false);
            } catch (Matched&) { assert(!invert); }
              catch (const std::runtime_error&) { assert(invert); }
            assert(called);
        }
    };
    // One binary64 step below the first binary32 value above one.
    // Projection succeeds only after validating the original choice.
    constexpr auto tape = "AAEAAAAC////HwAA8D8=";
    check(tape, 2.f, 0x1.000002p0f);
    bool completed = false;
    try {
        hegel::test([&](hegel::TestCase& tc) {
            hegel::generators::FloatsParams<float> bounds{};
            bounds.min_value_exclusive = 1.f;
            (void)tc.draw(hegel::generators::floats<float>(bounds));
            completed = true;
        }, {}, {tape});
        assert(false);
    } catch (const std::invalid_argument&) {
        assert(!completed);
    }
    try {
        hegel::test([&](hegel::TestCase& tc) {
            hegel::generators::FloatsParams<double> bounds{};
            bounds.min_value_exclusive = 1.;
            double x = tc.draw(hegel::generators::floats<double>(bounds));
            assert(std::bit_cast<uint64_t>(x) == 0x3ff000001fffffffULL);
            if (x == 0x1.000002p0) throw Matched{};
            completed = true;
        }, {}, {tape});
        assert(false);
    } catch (const std::runtime_error&) {
        assert(completed);
    }
    check("AAEAAAAC/////////8c=", -0.f, -0.f);
    check("AAEAAAAC/////////8c=", -0x1p74f, -0x1p74f);
    check("AAEAAAAC/v///////8c=", -0x1p74f, -0x1p76f);
}
