#pragma once
#include <cassert>

// Compile this callback against each public facade. The supplied helper
// encodes the exact consumed tape, including the final reduced suffix.
template<class Encode>
void test_counted(Encode encode) {
    struct Found {};
    const std::string wide = "AXicY2YAAi5GIMEEoRghlCIAAlUASQ==";
    try {
        hegel::test([&](hegel::TestCase& tc) {
            assert(tc.draw_counted(66,true)==std::vector<size_t>({1,33}));
            throw Found{};
        },{}, {wide});
        assert(false);
    } catch (const Found&) {}
    size_t calls = 0;
    std::vector<size_t> last;
    auto all = [&](hegel::TestCase& tc) {
        ++calls;
        last = tc.draw_counted(11);
        throw Found{};
    };
    try { hegel::test(all,{.test_cases=1,.seed=16}); assert(false); }
    catch (const Found&) {}
    // Repeated groups 9, 3, 1 are removed together before trying count zero.
    assert(calls==74 && last.empty());

    std::string tape;
    auto filtered = [&](hegel::TestCase& tc) {
        last = tc.draw_counted(6,true);
        tc.assume(last.size()%3==0);
        if (!last.empty()) {
            tape = encode(tc);
            throw Found{};
        }
    };
    try { hegel::test(filtered,{.test_cases=32,.seed=55}); assert(false); }
    catch (const Found&) {}
    assert(last==std::vector<size_t>(3,0));
    auto blob = tape;
    tape.clear();
    last.clear();
    try { hegel::test(filtered,{}, {blob}); assert(false); }
    catch (const Found&) {}
    assert(tape==blob && last==std::vector<size_t>(3,0));
    bool completed = false;
    try {
        hegel::test([&](hegel::TestCase& tc) {
            completed = tc.draw_counted(6,true)==last;
        },{}, {blob});
        assert(false);
    } catch (const std::runtime_error&) {}
    assert(completed);
    hegel::test([](hegel::TestCase& tc) {
        auto xs = tc.draw_counted(32,true);
        for (auto x : xs) assert(x*xs.size()<=32);
    }, {.test_cases=128,.seed=1452031});
}
