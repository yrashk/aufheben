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
    check("AAEAAAAC/////////8c=", -0.f, -0.f);
    check("AAEAAAAC/////////8c=", -0x1p74f, -0x1p74f);
    check("AAEAAAAC/v///////8c=", -0x1p74f, -0x1p76f);
}
