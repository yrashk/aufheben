#include <hegel/hegel.h>
#include <cassert>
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

struct Found { int value; };
int main() {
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
    std::cout << "12 upstream cases, native combinators, shrinking and replay passed\n";
}
