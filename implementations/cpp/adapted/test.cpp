#include <hegel/hegel.h>
#include <cassert>
#include "../test_counted.h"
#include "../test_dependent.h"
#include "../test_streams.h"
#include "../test_endpoints.h"
#include <iostream>
namespace gs = hegel::generators;

// Selected upstream GoogleTest bodies, with a standalone assertion harness.
// The custom Point supplies a printer because reflection is disabled.
#define TEST(group, name) static void group##_##name()
#define EXPECT_EQ(a,b) assert((a)==(b))
#define EXPECT_TRUE(test) assert(test)
#define EXPECT_NO_THROW(test) do { (void)(test); } while (false)
#define EXPECT_THROW(test,type) do { bool caught=false; try { (void)(test); } \
    catch (const type&) { caught=true; } assert(caught); } while(false)

struct Point {
    int x,y;
    void print_to(hegel::Printer& p) const { p.repr(x); p.separator(); p.repr(y); }
};
TEST(Compose, DeducesTypeFromLambdaReturn) {
    auto gen = gs::compose([](const hegel::TestCase& tc) {
        int x = tc.draw(gs::integers<int>());
        int y = tc.draw(gs::integers<int>());
        return Point{x, y};
    });
    static_assert(std::is_same_v<decltype(gen), gs::Generator<Point>>);
    static_assert(std::is_same_v<decltype(gen)::value_type, Point>);

    hegel::test([&gen](hegel::TestCase& tc) { tc.draw(gen); });
}

TEST(Compose, TrailingReturnTypeForcesGeneratorType) {
    auto gen = gs::compose([](const hegel::TestCase& tc) -> long {
        return tc.draw(gs::integers<int>());
    });
    static_assert(std::is_same_v<decltype(gen), gs::Generator<long>>);

    hegel::test([&gen](hegel::TestCase& tc) { tc.draw(gen); });
}
TEST(Deferred, SetTwiceThrows) {
    auto def = gs::deferred<int>();
    def.set(gs::just(1));
    EXPECT_THROW(def.set(gs::just(2)), std::runtime_error);
}
TEST(JustOverload, StringLiteralDefaultsToString) {
    auto g = gs::just("hello");
    static_assert(
        std::is_same_v<decltype(g), gs::Generator<std::string>>,
        "just(\"hello\") should deduce Generator<std::string> via the "
        "const char* overload");
}

TEST(JustOverload, ExplicitCharPtrKeepsCharPtr) {
    auto g = gs::just<const char*>("hello");
    static_assert(std::is_same_v<decltype(g), gs::Generator<const char*>>,
                  "just<const char*>(\"hello\") should select the template and "
                  "yield Generator<const char*>");
}

namespace {
    // A type with no public fields for reflect-cpp and no default
    // constructor - unambiguously non-serializable. just() and
    // sampled_from() never hand T to the engine (they only draw an index,
    // if anything), so this must still work.
    class OpaqueHandle {
      public:
        explicit OpaqueHandle(int id) : id_(id) {}
        int id() const { return id_; }
        bool operator==(const OpaqueHandle& other) const {
            return id_ == other.id_;
        }

      private:
        int id_;
    };
} // namespace

TEST(NonSerializable, JustWorksWithOpaqueType) {
    auto gen = gs::just(OpaqueHandle{42});
    hegel::test([&gen](hegel::TestCase& tc) {
        OpaqueHandle drawn = tc.draw_silent(gen);
        EXPECT_EQ(drawn.id(), 42);
    });
}

TEST(NonSerializable, SampledFromWorksWithOpaqueType) {
    std::vector<OpaqueHandle> options;
    options.emplace_back(1);
    options.emplace_back(2);
    options.emplace_back(3);
    auto gen = gs::sampled_from(options);
    hegel::test([&gen](hegel::TestCase& tc) {
        OpaqueHandle drawn = tc.draw_silent(gen);
        EXPECT_TRUE(drawn == OpaqueHandle{1} || drawn == OpaqueHandle{2} ||
                    drawn == OpaqueHandle{3});
    });
}

TEST(Validation, OneOfEmptyVector) {
    EXPECT_THROW(gs::one_of(std::vector<gs::Generator<int>>{}),
                 std::invalid_argument);
}
TEST(CompositeFallback, SampledFromEmptyThrows) {
    EXPECT_THROW(gs::sampled_from(std::vector<int>{}), std::invalid_argument);
}
TEST(Validation, WeightedBooleansProbability) {
    EXPECT_THROW(gs::weighted_booleans(-0.1), std::invalid_argument);
    EXPECT_THROW(gs::weighted_booleans(1.1), std::invalid_argument);
    EXPECT_THROW(gs::weighted_booleans(std::nan("")), std::invalid_argument);
    EXPECT_NO_THROW(gs::weighted_booleans(0.0));
    EXPECT_NO_THROW(gs::weighted_booleans(1.0));
}
TEST(Validation, IntegersMinGreaterThanMax) {
    EXPECT_THROW(gs::integers<int>({.min_value = 10, .max_value = 5}),
                 std::invalid_argument);
}

TEST(Validation, IntegersMinEqualMaxDoesNotThrow) {
    EXPECT_NO_THROW(gs::integers<int>({.min_value = 5, .max_value = 5}));
}

// Adapted from tests/test_generators_collections.cpp at d3a78cb7.
// Local settings provide the seed and the engine has no database.
#define EXPECT_GE(a,b) assert((a)>=(b))
#define EXPECT_LE(a,b) assert((a)<=(b))
TEST(Arrays, DrawsExactlyNInRange) {
    hegel::test(
        [](hegel::TestCase& tc) {
            std::array<int, 4> a = tc.draw(gs::arrays<int, 4>(
                gs::integers<int>({.min_value = 0, .max_value = 9})));
            static_assert(std::tuple_size_v<decltype(a)> == 4);
            for (int x : a) {
                EXPECT_GE(x, 0);
                EXPECT_LE(x, 9);
            }
        },
        hegel::Settings{.test_cases = 100,
                        .seed = 42});
}

TEST(Arrays, NestsInsideOtherGenerators) {
    hegel::test(
        [](hegel::TestCase& tc) {
            auto rows = tc.draw(gs::vectors(
                gs::arrays<int, 2>(gs::integers<int>()), {.max_size = 3}));
            EXPECT_LE(rows.size(), 3u);
            for (const std::array<int, 2>& row : rows) {
                EXPECT_EQ(row.size(), 2u);
            }
        },
        hegel::Settings{.test_cases = 100,
                        .seed = 42});
}

TEST(Validation, VectorsMaxSizeLessThanMinSize) {
    EXPECT_THROW(
        gs::vectors(gs::integers<int>(), {.min_size = 10, .max_size = 5}),
        std::invalid_argument);
}

TEST(Validation, SetsMaxSizeLessThanMinSize) {
    EXPECT_THROW(gs::sets(gs::integers<int>(), {.min_size = 10, .max_size = 5}),
                 std::invalid_argument);
}

TEST(UniqueBy, KeysAreDistinct) {
    hegel::test(
        [](hegel::TestCase& tc) {
            auto xs = tc.draw(gs::vectors(
                gs::integers<int>({.min_value = 0, .max_value = 100}), {},
                [](const int& x) { return x % 10; }));
            std::set<int> keys;
            for (int x : xs) {
                EXPECT_TRUE(keys.insert(x % 10).second);
            }
            EXPECT_LE(xs.size(), 10u);
        },
        hegel::Settings{.test_cases = 100,
                        .seed = 42});
}

TEST(Validation, VectorsUniqueAndUniqueByTogether) {
    EXPECT_THROW(gs::vectors(gs::integers<int>(), {.max_size = {}, .unique = true},
                             [](const int& x) { return x; }),
                 std::invalid_argument);
}

struct Found { int value; };
int main() {
    test_endpoints();
    test_big_dependent();
    test_streams([](auto& tc) { return aufheben_cpp::detail::blob(tc.state().consumed()); });
    test_counted([](auto& tc) { return aufheben_cpp::detail::blob(tc.state().consumed()); });
    auto tree_sum = [](auto child) {
        return gs::tuples(child,child).map([](auto pair) {
            return std::get<0>(pair)+std::get<1>(pair);
        });
    };
    auto leaf=gs::integers<int>({-3,3});
    EXPECT_THROW(gs::recursive(leaf,tree_sum,{2,0}),std::invalid_argument);
    auto tree=gs::recursive(leaf,tree_sum,{2,11});
    try {
        hegel::test([&](hegel::TestCase& tc) {
            int value=tc.draw(tree);
            assert(tc.state().consumed().size()==11);
            throw Found{value};
        },{},{"AXic42ZgYGBkZOBiBNLsQALM+McIAlAOM4zBwMgAACD9AUo="});
        assert(false);
    } catch (const Found& f) { assert(f.value==3); }
    hegel::test([](hegel::TestCase& tc) {
        auto ch=tc.draw(gs::characters({.min_codepoint=0x1f680,.max_codepoint=0x1f680}));
        assert(ch=="🚀");
        auto repeated=tc.draw(gs::text({.min_size=2,.max_size=2,.alphabet=ch}));
        assert(repeated==ch+ch);
        assert(tc.draw(gs::binary({5,5})).size()==5);
        assert(tc.draw(gs::ip_addresses({4})).find('.')!=std::string::npos);
        assert(tc.draw(gs::ip_addresses({6})).find(':')!=std::string::npos);
        auto id=tc.draw(gs::uuids({4}));
        assert(id.size()==36 && id[14]=='4');
    },{.test_cases=24,.seed=195});
    Arrays_DrawsExactlyNInRange();
    Arrays_NestsInsideOtherGenerators();
    Validation_VectorsMaxSizeLessThanMinSize();
    Validation_SetsMaxSizeLessThanMinSize();
    UniqueBy_KeysAreDistinct();
    Validation_VectorsUniqueAndUniqueByTogether();
    hegel::test([](hegel::TestCase& tc) {
        auto g = gs::integers<int>({0,20});
        auto xs = tc.draw(gs::maps(g,gs::booleans(),{1,4}));
        assert(!xs.empty() && xs.size()<=4);
        auto pair = tc.draw(gs::tuples(g,gs::booleans()));
        assert(std::get<0>(pair)>=0);
        auto repeated = tc.draw(gs::samples({1,2},{4,4}));
        assert(repeated.size()==4);
    }, {.test_cases=32,.seed=8});
    EXPECT_THROW(gs::maps(std::vector<int>{1,1}, gs::booleans()), std::invalid_argument);
    EXPECT_THROW(gs::maps(std::vector<int>{1}, gs::booleans(), {2,3}), std::invalid_argument);
    hegel::test([](hegel::TestCase& tc) {
        auto keys = std::vector<std::string>{"a/b","b"};
        auto xs = tc.draw(gs::maps(keys, gs::booleans(), {2,3}));
        assert(xs.size()==2 && xs.contains("a/b") && xs.contains("b"));
        assert(tc.state().choices().size()==4);
    }, {.test_cases=32,.seed=8});
    size_t calls = 0;
    int threshold = 7;
    std::vector<int> last;
    auto sum = [&](hegel::TestCase& tc) {
        ++calls;
        last = tc.draw(gs::vectors(gs::integers<int>({0,9}),{0,6}));
        if (std::accumulate(last.begin(),last.end(),0)>=threshold) throw Found{last.back()};
    };
    EXPECT_THROW(hegel::test(sum,{.test_cases=32,.seed=42}), Found);
    assert(calls==69 && last==std::vector<int>{7});
    const std::vector<std::string> replay{"AAMAAAABAQAKAQAAAAcBAA=="};
    EXPECT_THROW(hegel::test(sum,{},replay), Found);
    assert(calls==70 && last==std::vector<int>{7});
    ++threshold;
    EXPECT_THROW(hegel::test(sum,{},replay), std::runtime_error);
    assert(calls==71 && last==std::vector<int>{7});
    // F160. A vector with three required elements must still shrink.
    calls = 0;
    threshold = 1;
    auto required = [&](hegel::TestCase& tc) {
        ++calls;
        last = tc.draw(gs::vectors(gs::integers<int>({0,2}),{3,4}));
        if (std::accumulate(last.begin(),last.end(),0)>=threshold) throw Found{last.back()};
    };
    EXPECT_THROW(hegel::test(required,{.test_cases=1,.seed=1451875}), Found);
    assert((calls==58 && last==std::vector<int>{0,0,1}));
    const std::vector<std::string> required_blob{"AXicY2dgYGBkZOBiZMDGANIAA7AAMQ=="};
    EXPECT_THROW(hegel::test(required,{},required_blob), Found);
    assert((calls==59 && last==std::vector<int>{0,0,1}));
    ++threshold;
    EXPECT_THROW(hegel::test(required,{},required_blob), std::runtime_error);
    assert(calls==60);
    mpz_class edge = mpz_class(1)<<511;
    auto large = gs::big_integers(edge+1,edge+3);
    const std::string blob = "AXicpcQxAQAACALB19FWNiM6dOCGG+I+LRVhFlkAzw==";
    struct WideFailure {};
    for (bool replay : {false,true}) {
        mpz_class last;
        auto body = [&](hegel::TestCase& tc) {
            last = tc.draw(large);
            if (last >= edge+2) throw WideFailure{};
        };
        std::vector<std::string> tapes;
        if (replay) tapes.push_back(blob);
        EXPECT_THROW(hegel::test(body,{.test_cases=64,.seed=1},tapes),WideFailure);
        assert(last==edge+2);
    }
    Compose_DeducesTypeFromLambdaReturn();
    Compose_TrailingReturnTypeForcesGeneratorType();
    Deferred_SetTwiceThrows();
    JustOverload_StringLiteralDefaultsToString();
    JustOverload_ExplicitCharPtrKeepsCharPtr();
    NonSerializable_JustWorksWithOpaqueType();
    NonSerializable_SampledFromWorksWithOpaqueType();
    Validation_OneOfEmptyVector();
    CompositeFallback_SampledFromEmptyThrows();
    Validation_WeightedBooleansProbability();
    Validation_IntegersMinGreaterThanMax();
    Validation_IntegersMinEqualMaxDoesNotThrow();

    auto alias = gs::one_of<int>({gs::just(7), gs::integers<int>({7,7}),
                                  gs::sampled_from(std::vector<int>{7,7})});
    auto pairs = gs::vectors(gs::tuples(alias,alias), {1,4});
    hegel::test([&](hegel::TestCase& tc) {
        auto rows = tc.draw(pairs);
        assert(!rows.empty() && rows.size() <= 4);
        for (auto [a,b] : rows) assert(a == 7 && b == 7);
    }, {.test_cases=64,.seed=784363408});

    auto g = gs::integers<int>({-100,100});
    hegel::test([&](hegel::TestCase& tc) {
        int x = tc.draw("even",g.filter([](int n){return n%2==0;}));
        assert(x%2 == 0);
        assert(tc.draw(g.map([](int n){return 2*n;}))%2==0);
        auto dependent = g.flat_map([](int n){return gs::integers<int>({n,n});});
        assert(std::abs(tc.draw(dependent))<=100);
        auto choice = tc.draw(gs::one_of<int>({gs::just(1),gs::just(3)}));
        assert(choice==1 || choice==3);
        auto val = tc.draw(gs::floats<float>());
        (void)val;
        assert(tc.draw(gs::weighted_booleans(1)));
        assert(!tc.draw(gs::weighted_booleans(0)));
        hegel::Document doc(80);
        auto printed = tc.draw_and_print(g,doc.printer());
        assert(std::move(doc).finish()==std::to_string(printed));
    }, {.test_cases=64,.seed=243});
    auto fail = [&](hegel::TestCase& tc) {
        auto x = tc.draw(g);
        if (x>=10) throw Found{x};
    };
    for (const auto& blobs : {std::vector<std::string>{},std::vector<std::string>{"AAEAAAAACgEAAAAK"}}) {
        try { hegel::test(fail,{.test_cases=32,.seed=2},blobs); assert(false); }
        catch (const Found& f) { assert(f.value==10); }
    }
    EXPECT_THROW(hegel::test([&](hegel::TestCase& tc) { (void)tc.draw(g); },{},
                              {"AAEAAAAACgEAAAAK"}),std::runtime_error);
    EXPECT_THROW(hegel::test([](hegel::TestCase& tc) { (void)tc.draw(gs::floats<float>()); },{},
                              {"AAEAAAAACgEAAAAK"}),std::invalid_argument);
    std::cout << "18 upstream cases, native combinators, shrinking and replay passed\n";
}
