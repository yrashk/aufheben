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
    // Repeating 65,600 at distances 5,579 and 8,171 exercises both
    // new DEFLATE distance symbols. The second body fills 8,192 bytes.
    auto distant = [&](size_t n, const std::string& saved) {
        try {
            hegel::test([&](hegel::TestCase& tc) {
                auto readings = tc.draw_counted(65600,false);
                assert(readings.size()==n);
                for (size_t i=0; i<n; ++i) {
                    size_t value = (i==0 || i==n-1) ? 65600 : i<=14 ? 1 : 128;
                    assert(readings[i]==value);
                }
                assert(encode(tc)==saved);
                throw Found{};
            },{}, {saved});
            assert(false);
        } catch (const Found&) {}
    };
    distant(700,"AXic7dihFcAgFAPAQN2fqqN1sHa3wnssgMCdycXF5+tJasbbU9fwTku1Uc4yJ5+QJEmSJEmSJHddV+4PBiB47Q==");
    distant(1024,"AXic7dmxDYBADANAB77KVIzG6ASJDdB31/jceQDXStLHRFb6HK5Uuqbs5Z28Q5IkSZIkSZIkSZIk//hd/Q91qyi4");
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
