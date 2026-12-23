#pragma once
#include <cassert>

// Same property and replay assertions through both C++ frontends.
template<class Encode>
void test_streams(Encode encode) {
    namespace gs = hegel::generators;
    struct Found {};
    int calls = 0, threshold = 4, last = -1;
    std::string tape;
    auto nested = [&](hegel::TestCase& tc) {
        ++calls;
        auto&& leaf = tc.branch().branch();
        last = leaf.draw(gs::integers<int>({0,100}));
        tape = encode(tc);
        if (last >= threshold) throw Found{};
    };
    try { hegel::test(nested,{.test_cases=20,.seed=1}); assert(false); }
    catch (const Found&) {}
    assert(calls==118 && last==4 && tape=="AXicY2RgYGBlhBEMXCCSBQABGwAd");
    try { hegel::test(nested,{},{tape}); assert(false); }
    catch (const Found&) {}
    threshold = 5;
    try { hegel::test(nested,{},{tape}); assert(false); }
    catch (const std::runtime_error&) {}
    assert(calls==120 && last==4);

    auto siblings = [&](hegel::TestCase& tc) {
        tc.disable_branch_shrinking();
        auto&& left = tc.branch();
        auto&& right = tc.branch();
        auto x = right.draw(gs::integers<int>({0,100}));
        auto b = tc.draw(gs::booleans());
        auto y = left.draw(gs::integers<int>({0,100}));
        if (x+b+y>=4) {
            assert(x==14 && !b && y==97);
            tape = encode(tc);
            throw Found{};
        }
    };
    try { hegel::test(siblings,{.test_cases=20,.seed=1}); assert(false); }
    catch (const Found&) {}
    assert(tape=="AXicY2ZgYGBlBBIMXCAyEYnNx8gAAAhzAJY=");
    try { hegel::test(siblings,{},{tape}); assert(false); }
    catch (const Found&) {}

    // The first mutation copies parent choices while preserving its child.
    calls = 0;
    hegel::test([&](hegel::TestCase& tc) {
        auto gen = gs::big_integers(0,100);
        auto x = tc.branch().draw(gen);
        auto a = tc.draw(gen);
        auto b = tc.draw(gen);
        if (++calls==11) assert(x==15 && a==80 && b==80);
    },{.test_cases=20,.seed=1});
    assert(calls==20);

    // A Boolean before the first integer must participate in mutations too.
    calls = 0;
    hegel::test([&](hegel::TestCase& tc) {
        auto&& child = tc.branch();
        auto gen = gs::big_integers(0,100);
        bool a = tc.draw(gs::booleans());
        auto x = tc.draw(gen);
        bool b = tc.draw(gs::booleans());
        auto y = child.draw(gen);
        if (++calls==11) assert(a && x==51 && b && y==15);
    },{.test_cases=20,.seed=1});
    assert(calls==20);

    // Structural attempts can leave only the second sibling readable.
    calls = 0;
    int x = 0, y = 0;
    auto reverse = [&](hegel::TestCase& tc) {
        ++calls;
        auto&& left = tc.branch();
        auto&& right = tc.branch();
        y = right.draw(gs::integers<int>({0,100}));
        if (calls==10) assert(y==14);
        x = left.draw(gs::integers<int>({0,100}));
        if (x+y>=4) {
            tape = encode(tc);
            throw Found{};
        }
    };
    try { hegel::test(reverse,{.test_cases=1,.seed=1}); assert(false); }
    catch (const Found&) {}
    assert(calls==111 && x==0 && y==4 && tape=="AXicY2JgYGBlBBIMXGASic0CAAI0ACk=");
    try { hegel::test(reverse,{},{tape}); assert(false); }
    catch (const Found&) {}
    assert(calls==112 && x==0 && y==4);

    // An unequal maximum prevents moving the entire sum to the second draw.
    calls = 0;
    threshold = 12;
    auto transfer = [&](hegel::TestCase& tc) {
        ++calls;
        auto&& leaf = tc.branch().branch();
        x = leaf.draw(gs::integers<int>({0,255}));
        y = leaf.draw(gs::integers<int>({0,9}));
        if (x+y>=threshold) {
            tape = encode(tc);
            throw Found{};
        }
    };
    try { hegel::test(transfer,{.test_cases=20,.seed=1}); assert(false); }
    catch (const Found&) {}
    assert(calls==166 && x==3 && y==9 && tape=="AXicY2RgYGBlBBFMQIKBC8RkhlCcAAI6ADE=");
    threshold = 13;
    try { hegel::test(transfer,{},{tape}); assert(false); }
    catch (const std::runtime_error&) {}
    assert(calls==167 && x==3 && y==9);
}
