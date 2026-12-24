#include <hegel/hegel.h>
#include <cassert>
#include "test_counted.h"
#include "test_dependent.h"
#include "test_streams.h"
#include "test_endpoints.h"
#include <limits>

namespace gs = hegel::generators;
struct Failure {};

template<class Exception, class Body>
void expect(Body body) {
    try { body(); }
    catch (const Exception&) { return; }
    throw std::logic_error("expected exception");
}

int main() {
    test_endpoints();
    // F258 forces the code length alphabet past seven bits before limiting.
    const std::string header_case = "AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQBydVBTUH/7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhTW4MrOhamLf4FPg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw=";
    assert(hegel::detail::blob(hegel::detail::decode(header_case)) == header_case);
    test_big_dependent();
    test_streams([](auto& tc) { return hegel::detail::blob(tc.consumed()); });
    test_counted([](auto& tc) { return hegel::detail::blob(tc.consumed()); });
    // A 300-byte body reaches DEFLATE length 258, with no extra bits.
    hegel::detail::Big block_edge = hegel::detail::Big(1)<<2312;
    assert(hegel::detail::blob({block_edge})==
           "AXic7cAxAQAADMIw+k7G/IsEBxggKO7RNBg2EAAw");
    hegel::detail::Big block_limit = hegel::detail::Big(1)<<8104;
    assert(hegel::detail::blob({block_limit})==
           "AXic7cCxEQAACMJAODv3n9Va9iBvxd4IQBs/DjIBBg==");
    const hegel::detail::Big marker("91020243411355680035258945");
    const hegel::detail::Big far = marker + (marker << 32400) + (hegel::detail::Big(1) << 32680);
    assert(hegel::detail::blob({far}) == "AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW");
    for (int n=0; n<=300; ++n) {
        for (int period : {1,2,3,7,16,31,49,64,111}) {
            std::vector<uint8_t> body(n), decoded(301);
            for (int i=0; i<n; ++i) body[i] = uint8_t((i%period)*131+254);
            auto packed = hegel::detail::short_block::pack(body);
            uLongf size = decoded.size();
            assert(uncompress(decoded.data(),&size,packed.data(),packed.size())==Z_OK);
            decoded.resize(size);
            assert(body==decoded);
        }
    }
    mpz_class edge = mpz_class(1)<<511;
    assert(hegel::detail::blob({mpz_class(edge+2)})=="AXicpcQxAQAACALB19FWNiM6dOCGG+I+LRVhFlkAzw==");
    for (int sign : {-1,1}) {
        mpz_class target = sign*(edge+2)-(sign<0);
        auto gen = gs::big_integers(target-1,target+1);
        mpz_class last;
        expect<Failure>([&] {
            hegel::test([&](hegel::TestCase& tc) {
                last = tc.draw(gen);
                if (sign*last>=sign*target) throw Failure{};
            }, {.test_cases=64,.seed=1});
        });
        assert(last==target);
    }
    // Include signed byte boundaries and a length needing more than one byte.
    for (unsigned n : {63,127,128,129,255,511,1024,2048}) {
        mpz_class limit = mpz_class(1)<<n;
        auto gen = gs::big_integers(-limit,limit);
        hegel::test([&](hegel::TestCase& tc) {
            auto value = tc.draw(gen);
            assert(-limit<=value && value<=limit);
        }, {.test_cases=100,.seed=n});
        for (int sign : {-1,1}) {
            mpz_class value = sign*limit;
            auto encoded = hegel::detail::blob({value,true});
            expect<Failure>([&] {
                hegel::test([&](hegel::TestCase& tc) {
                    assert(tc.draw(gen)==value);
                    assert(tc.draw(gs::booleans()));
                    throw Failure{};
                }, {}, {encoded});
            });
            expect<std::invalid_argument>([&] {
                hegel::test([&](hegel::TestCase& tc) {
                    tc.draw(gs::big_integers(-limit+1,limit-1));
                    tc.draw(gs::booleans());
                    throw Failure{};
                }, {}, {encoded});
            });
        }
    }
    expect<std::invalid_argument>([]{ gs::big_integers(1,0); });
    // Generate Boolean programs with the engine, then check monotonicity
    // under a shared seed and the distinction between forced and fresh draws.
    uint64_t seed = 0;
    hegel::test([&](hegel::TestCase& outer) {
        unsigned n = 0;
        for (int i = 0; i < 8; ++i) n = 2*n + outer.draw(gs::booleans());
        hegel::Settings settings{.test_cases = 12, .seed = seed++};
        auto sample = [&](double p) {
            std::vector<bool> values;
            hegel::test([&](hegel::TestCase& tc) {
                bool x = tc.draw(gs::weighted_booleans(p));
                assert(std::get<hegel::BooleanChoice>(tc.choices().front()).forced == (p == 0 || p == 1));
                if (p == 0 || p == 1) assert(x == (p == 1));
                values.push_back(x);
            }, settings);
            return values;
        };
        auto a = sample(n / 256.0), b = sample((n+1) / 256.0);
        assert(a.size() == 12 && b.size() == 12);
        for (size_t i = 0; i < a.size(); ++i) assert(!a[i] || b[i]);
    }, {.test_cases = 100, .seed = 42});
    assert(seed == 100);
    expect<std::invalid_argument>([] { gs::weighted_booleans(std::numeric_limits<double>::quiet_NaN()); });
    expect<std::invalid_argument>([] { gs::weighted_booleans(1.01); });
    auto fail = [](hegel::TestCase& tc) { if (tc.draw(gs::booleans())) throw Failure{}; };
    expect<Failure>([&] { hegel::test(fail, {.test_cases = 12, .seed = 42}); });
    // hegeltest 0.6.1 over libhegel 0.53.8, fail when true, seed 42.
    expect<std::invalid_argument>([] { gs::ip_addresses({.v=5}); });
    hegel::test([](hegel::TestCase& tc) {
        auto address = tc.draw(gs::ip_addresses());
        unsigned char bytes[16];
        int family = address.find(':') == std::string::npos ? AF_INET : AF_INET6;
        assert(inet_pton(family,address.c_str(),bytes) == 1);
        assert((std::get<hegel::IntegerChoice>(tc.choices()[0]).value == 0) == (family == AF_INET));
    }, {.test_cases=128,.seed=42});
    // Hand-built tapes independently replayed through hegeltest 0.6.1.
    for (int v : {4,6}) {
        auto body = [v](hegel::TestCase& tc) {
            auto address = tc.draw(gs::ip_addresses({.v=v}));
            assert(address == (v == 4 ? "255.255.255.255" : "fdff:ffff:ffff:ffff:ffff:ffff:ffff:ffff"));
            auto host = std::get<hegel::IntegerChoice>(tc.choices().at(2));
            assert(host.value == host.hi);
            assert(host.hi == (v == 4 ? 0 : (hegel::detail::Wide(1)<<121)-1));
            throw Failure{};
        };
        const std::string encoded = v == 4 ? "AXicY2YAAi5GIMEIocQhFAMAAtUAPQ==" :
                                              "AXicY2YAAi5GIMEIoYQYuASA1H9UwAgAjZsPOQ==";
        expect<Failure>([&] { hegel::test(body, {}, {encoded}); });
    }
    expect<std::invalid_argument>([] {
        hegel::test([](hegel::TestCase& tc) { tc.draw(gs::ip_addresses({4})); },
                    {}, {"AXicY2YAAi5GIMEIoYQYuASA1H9UwAgAjZsPOQ=="});
    });

    // The engine records a binary64 choice before narrowing for the callback.
    auto remap = [](hegel::TestCase& tc) {
        double value = tc.draw(gs::floats<float>());
        auto raw = std::get<hegel::FloatChoice>(tc.choices().back()).value;
        assert(raw == 0x1.6c686c243a7f7p+735);
        assert(std::bit_cast<uint64_t>(value)==0xc7c39793c0000000ULL);
    };
    hegel::test(remap,{.test_cases=1,.seed=1});
    expect<Failure>([&] {
        hegel::test([&](hegel::TestCase& tc) { remap(tc); throw Failure{}; },
                    {}, {"AAEAAAAC96dDwobG5m0="});
    });
    // libhegel 0.53.8 failure at seed 1, width 32, interval [1.25,2].
    auto bounded = gs::floats<float>({.min_value=1.25f,.max_value=2.f});
    expect<Failure>([&] {
        hegel::test([&](hegel::TestCase& tc) {
            assert(tc.draw(bounded)==2);
            throw Failure{};
        }, {}, {"AAEAAAACAAAAAAAAAEA="});
    });
    expect<std::invalid_argument>([&] {
        hegel::test([&](hegel::TestCase& tc) { tc.draw(bounded); }, {}, {"AAEAAAAC96dDwobG5m0="});
    });
    expect<std::invalid_argument>([] { gs::floats<double>({.min_value=1,.allow_nan=true}); });
    expect<std::invalid_argument>([] { gs::floats<float>({.max_value=1,.min_value_exclusive=1}); });
    for (uint64_t bits : {0x8000000000000000ULL,0x7ff8000000001234ULL,0x7ff0000000000000ULL}) {
        auto blob = hegel::detail::blob({hegel::detail::FloatBits{bits}});
        auto tape = hegel::detail::decode(blob);
        hegel::TestCase tc(std::nullopt,&tape);
        assert(std::bit_cast<uint64_t>(tc.draw(gs::floats<double>())) == bits);
    }
    hegel::test([](hegel::TestCase& tc) {
        auto a = tc.draw(gs::integers<int>({-200,200}));
        auto b = a + tc.draw(gs::integers<int>({1,100}));
        auto x = tc.draw(gs::floats<double>({.min_value_exclusive=double(a),.max_value_exclusive=double(b)}));
        assert(a < x && x < b);
        auto y = tc.draw(gs::floats<float>({.allow_infinity=false,.allow_subnormal=false}));
        assert(std::isnan(y) || y==0 || std::isnormal(y));
    }, {.test_cases=256,.seed=78});

    expect<std::invalid_argument>([] { gs::sampled_from(std::vector<int>{}); });
    expect<std::invalid_argument>([] { gs::subsequences({1,2},{.min_size=3}); });
    expect<std::invalid_argument>([] { gs::samples({1},{2,2,false}); });
    hegel::test([](hegel::TestCase& tc) {
        auto n = tc.draw(gs::integers<size_t>({0,17}));
        std::vector<int> xs;
        for (size_t i=0;i<n;++i) xs.push_back(int(i%3));
        auto perm = tc.draw(gs::permutations(xs));
        assert(std::is_permutation(xs.begin(),xs.end(),perm.begin(),perm.end()));
        auto sub = tc.draw(gs::subsequences(xs,{n/2,n}));
        assert(sub.size()>=n/2 && sub.size()<=n);
        auto next = xs.begin();
        for (auto value : sub) {
            next = std::find(next,xs.end(),value);
            assert(next != xs.end());
            ++next;
        }
        auto sample = tc.draw(gs::samples({7},{.min_size=4,.max_size=4}));
        assert(sample == std::vector<int>(4,7));
        assert(tc.draw(gs::sampled_from({"only"})) == "only");
    }, {.test_cases=128,.seed=612});
    hegel::test([](hegel::TestCase& tc) {
        auto x = tc.draw(gs::integers<int>({-30,30}).filter([](int v){ return v%2; }));
        assert(x%2);
        auto flags = tc.draw(gs::integers<size_t>({2,7}).flat_map([](size_t n) {
            return gs::vectors(gs::booleans(),{n,n});
        }));
        assert(flags.size() >= 2 && flags.size() <= 7);
    }, {.test_cases=128,.seed=1024});
    expect<hegel::FailedHealthCheck>([] {
        hegel::test([](hegel::TestCase& tc) {
            tc.draw(gs::integers<int>({0,0}).filter([](int){return false;}));
        }, {.test_cases=2,.seed=42});
    });

    expect<std::invalid_argument>([] { gs::one_of(std::vector<hegel::Generator<int>>{}); });
    hegel::test([](hegel::TestCase& tc) {
        auto option = gs::one_of({gs::just(-1),gs::just(1)});
        auto pair = gs::tuples(option,gs::booleans());
        auto xs = tc.draw(gs::vectors(pair,{2,6}));
        assert(xs.size() >= 2 && xs.size() <= 6);
        for (auto [sign,flag] : xs) {
            assert(sign == -1 || sign == 1);
            (void)flag;
        }
    }, {.test_cases=128,.seed=71});
    // Repeated spans must retain both their opening and closing positions.
    hegel::TestCase grouped(std::nullopt);
    auto pair = gs::tuples(gs::booleans(),gs::integers<int>({-2,2}));
    grouped.draw(gs::vectors(pair,{2,2}));
    assert((grouped.span_groups().front() == hegel::detail::SpanGroup{{0,2},{2,4}}));

    struct Shape { unsigned depth, leaves, sum; };
    auto shapes = [](uint64_t depth,uint64_t leaves) {
        auto base = gs::integers<unsigned>({2,7}).map([](unsigned x){return Shape{0,1,x};});
        return gs::recursive(base,[](auto child){
            return gs::tuples(child,child).map([](auto pair){
                auto [left,right] = pair;
                return Shape{1+std::max(left.depth,right.depth),
                             left.leaves+right.leaves,left.sum+right.sum};
            });
        },{depth,leaves});
    };
    expect<std::invalid_argument>([&] { shapes(1,0); });
    hegel::test([&](hegel::TestCase& tc) {
        auto depth=tc.draw(gs::integers<unsigned>({0,10}));
        auto leaves=tc.draw(gs::integers<unsigned>({1,32}));
        auto shape=tc.draw(shapes(depth,leaves));
        assert(shape.depth <= depth && shape.leaves >= 1 && shape.leaves <= leaves);
        assert(shape.sum >= 2*shape.leaves && shape.sum <= 7*shape.leaves);
    }, {.test_cases=256,.seed=117});
    // Rust 0.53.8, seed 1, budget 1, fail on any binary branch.
    const std::string tree_blob="AXicY2dgYGBkYGRkZGDgAmIGJiQGAAJzACg=";
    expect<Failure>([&] {
        hegel::test([&](hegel::TestCase& tc) {
            auto shape=tc.draw(shapes(4,8));
            assert(shape.depth==1 && shape.leaves==2 && shape.sum==4);
            throw Failure{};
        }, {}, {tree_blob});
    });
    expect<std::invalid_argument>([&] {
        hegel::test([&](hegel::TestCase& tc){ tc.draw(shapes(0,8)); }, {}, {tree_blob});
    });

    // Raw and compressed Rust failures from properties/mixed_replay.py.
    for (size_t n : {1,32}) {
        auto mixed = gs::tuples(gs::floats<float>({.min_value=.5f,.max_value=1.5f}),
                                gs::binary({n,n}),
                                gs::text({.min_size=n,.max_size=n,.alphabet="🙂"}));
        std::string blob = n==1 ? "AAMAAAACAAAAAAAA8D8DAQAAAAAEAQAAAEL2AQA=" :
            "AXicxcoxDQAwCADBb6mQOiHBvxgmZgIGGLnktxfg0lzlM3s1WZzVEvEfKJw=";
        expect<Failure>([&] {
            hegel::test([&](hegel::TestCase& tc) {
                auto [x,data,text] = tc.draw(mixed);
                assert(x==1 && data==std::vector<uint8_t>(n,0));
                assert(text==hegel::detail::utf8(std::u32string(n,U'🙂')));
                throw Failure{};
            }, {}, {blob});
        });
        expect<std::invalid_argument>([&] {
            hegel::test([&](hegel::TestCase& tc){ tc.draw(gs::binary({n,n})); }, {}, {blob});
        });
    }

    // Exercise byte boundaries and independence of captured observations.
    expect<std::invalid_argument>([] { gs::binary({.min_size=10,.max_size=5}); });
    hegel::test([](hegel::TestCase& tc) {
        size_t lo = tc.draw(gs::integers<size_t>({0,257}));
        hegel::Generator<std::vector<uint8_t>> gen = gs::binary({lo,lo+9});
        auto data = tc.draw(gen);
        const auto& node = std::get<hegel::BinaryChoice>(tc.choices().back());
        assert(data.size() >= lo && data.size() <= lo+9 && node.value == data);
        auto encoded = hegel::detail::blob({data});
        assert(std::get<hegel::detail::Bytes>(hegel::detail::decode(encoded)[0]) == data);
        data.push_back(42);
        assert(node.value != data);
        assert(tc.draw(gs::binary({.max_size=0})).empty());
        auto large = tc.draw(gs::binary({.min_size=150}));
        assert(large.size() >= 150 && large.size() <= 250);
    }, {.test_cases=128,.seed=41});
    for (size_t n : {1,40}) {
        std::string encoded = n == 1 ? "AAEAAAADAQAAAAA=" : "AXicjcABDQAACAKwO8vQPyEV+OFjVwfJAC0=";
        expect<Failure>([&] {
            hegel::test([&](hegel::TestCase& tc) {
                assert(tc.draw(gs::binary({n,n})) == std::vector<uint8_t>(n));
                throw Failure{};
            }, {}, {encoded});
        });
        expect<std::invalid_argument>([&] {
            hegel::test([&](hegel::TestCase& tc) { tc.draw(gs::binary({n+1,n+1})); }, {}, {encoded});
        });
    }

    // A declared text suffix can contain non-scalar words if unused.
    for (uint32_t word : {0xd800u, 0xdfffu, 0x110000u, 0xffffffffu}) {
        hegel::detail::Bytes bytes{0, 2,0,0,0, 1,1, 4,1,0,0,0};
        for (int i=0; i<4; ++i) bytes.push_back(uint8_t(word >> (8*i)));
        auto encoded = hegel::detail::base64(bytes);
        expect<Failure>([&] {
            hegel::test([](hegel::TestCase& tc) {
                assert(tc.draw(gs::booleans()));
                throw Failure{};
            }, {}, {encoded});
        });
        expect<std::invalid_argument>([&] {
            hegel::test([](hegel::TestCase& tc) {
                tc.draw(gs::booleans());
                tc.draw(gs::text({.min_size=1,.max_size=1}));
            }, {}, {encoded});
        });
        bytes.pop_back();
        expect<std::invalid_argument>([&] { hegel::detail::decode(hegel::detail::base64(bytes)); });
    }

    // Unicode sizes count scalar values even for multi-byte UTF-8.
    expect<std::invalid_argument>([] { gs::text({.min_size=1,.alphabet=""}); });
    expect<std::invalid_argument>([] { gs::text({.alphabet="\xed\xa0\x80"}); });
    expect<std::invalid_argument>([] { gs::text({.alphabet="\xc0\x80"}); });
    expect<std::invalid_argument>([] { gs::text({.codec="ascii",.alphabet="abc"}); });
    expect<std::invalid_argument>([] { gs::characters({.codec="ascii",.include_characters="β"}); });
    expect<std::invalid_argument>([] { gs::characters({.include_characters="a",.exclude_characters="a"}); });
    hegel::test([](hegel::TestCase& tc) {
        auto digit = tc.draw(gs::characters({.codec="ascii",.min_codepoint=48,.max_codepoint=57,
                                              .include_characters="a",.exclude_characters="3"}));
        assert(digit.size() == 1 && digit.find_first_of("012456789a") == 0);
        auto s = tc.draw(gs::text({.min_size=3,.max_size=3,.alphabet=std::string("β🙂")+'\0'}));
        auto scalars = hegel::detail::from_utf8(s);
        assert(scalars.size() == 3 && hegel::detail::utf8(scalars) == s);
        assert(hegel::detail::decode(hegel::detail::blob({scalars})) == hegel::detail::Tape{scalars});
    }, {.test_cases=128,.seed=76});
    for (size_t n : {1,20}) {
        std::string encoded = n == 1 ? "AAEAAAAEAQAAALIDAAA=" : "AXicrcRBEQAACALBczSC/UOQEELw2B3gPmm7DFpgDj4=";
        expect<Failure>([&] {
            hegel::test([&](hegel::TestCase& tc) {
                auto value = tc.draw(gs::text({.min_size=n,.max_size=n,.alphabet="🙂β"}));
                assert(hegel::detail::from_utf8(value) == std::u32string(n,U'β'));
                throw Failure{};
            }, {}, {encoded});
        });
        expect<std::invalid_argument>([&] {
            hegel::test([&](hegel::TestCase& tc) { tc.draw(gs::text({.alphabet="ab"})); }, {}, {encoded});
        });
    }

    // UUID format and parameter cases adapted from upstream
    // tests/test_generators_strings.cpp (LICENSE.hegel).
    for (int bad : {-1,0,6})
        expect<std::invalid_argument>([&] { gs::uuids({.version=bad}); });
    hegel::test([](hegel::TestCase& tc) {
        int version = tc.draw(gs::integers<int>({1,5}));
        hegel::Generator<std::string> gen = gs::uuids({.version=version});
        auto uuid = tc.draw(gen);
        assert(uuid.size() == 36);
        for (size_t i = 0; i < uuid.size(); ++i) {
            if (i == 8 || i == 13 || i == 18 || i == 23) assert(uuid[i] == '-');
            else assert(std::string("0123456789abcdef").find(uuid[i]) != std::string::npos);
        }
        assert(uuid[14] == '0'+version);
        assert(std::string("89ab").find(uuid[19]) != std::string::npos);
        assert(tc.choices().size() == 3);
    }, {.test_cases=128,.seed=73});
    // Compressed Rust failure containing two zero words. The version
    // and variant bits are set on the output only.
    expect<Failure>([] {
        hegel::test([](hegel::TestCase& tc) {
            assert(tc.draw(gs::uuids({4})) == "00000000-0000-4000-8000-000000000000");
            for (const auto& node : tc.choices()) assert(std::get<hegel::IntegerChoice>(node).value == 0);
            throw Failure{};
        }, {}, {"AXicY2IAAi5GBgQFAAEFABk="});
    });
    expect<std::invalid_argument>([] {
        hegel::test([](hegel::TestCase& tc) { tc.draw(gs::uuids()); }, {}, {"AAEAAAABAQ=="});
    });
    const std::string blob = "AAEAAAABAQ==";
    expect<Failure>([&] { hegel::test(fail, {}, {blob}); });
    expect<std::runtime_error>([&] { hegel::test(fail, {}, {"AAEAAAABAA=="}); });
    expect<std::invalid_argument>([&] { hegel::test(fail, {}, {blob.substr(0,8)}); });
    expect<std::invalid_argument>([&] {
        hegel::test([](hegel::TestCase& tc) { tc.draw(gs::booleans()); }, {}, {"AAEAAAAACgEAAAAB"});
    });
    // A forced false replaces a saved true. An ordinary flag still needs a Boolean.
    expect<Failure>([&] {
        hegel::test([](hegel::TestCase& tc) {
            assert(!tc.draw(gs::weighted_booleans(0)));
            throw Failure{};
        }, {}, {blob});
    });
    expect<Failure>([&] {
        hegel::test([](hegel::TestCase&) { throw Failure{}; }, {}, {blob});
    });
    hegel::test([](hegel::TestCase& tc) {
        auto x = tc.draw(gs::integers<int>());
        auto y = tc.draw(gs::integers<int>());
        auto lo = std::min(x,y), hi = std::max(x,y);
        auto z = tc.draw(gs::integers<int>({lo,hi}));
        assert(lo <= z && z <= hi);
    }, {.test_cases = 1000, .seed = UINT64_MAX});
    expect<Failure>([] {
        hegel::test([](hegel::TestCase& tc) {
            if (tc.draw(gs::integers<int>({-100,100})) == 10) throw Failure{};
        }, {}, {"AAEAAAAACgEAAAAK"});
    });
    expect<Failure>([] {
        hegel::test([](hegel::TestCase& tc) {
            if (tc.draw(gs::integers<uint64_t>()) == UINT64_MAX) throw Failure{};
        }, {}, {"AXicY2QAAi5OIPEfChgALPsIDQ=="});
    });
    expect<Failure>([] {
        hegel::test([](hegel::TestCase& tc) {
            if (tc.draw(gs::integers<int64_t>()) == INT64_MIN) throw Failure{};
        }, {}, {"AXicY2QAAi4OBjhoAAABhgCU"});
    });
    expect<std::invalid_argument>([] {
        hegel::test([](hegel::TestCase& tc) { tc.draw(gs::integers<int>({-1,1})); },
                    {}, {"AAEAAAAACgEAAAAK"});
    });
    expect<std::invalid_argument>([&] { hegel::test(fail, {}, {"AAEAAAAACgEAAAAK"}); });
    struct Threshold { int value; };
    hegel::test([](hegel::TestCase& outer) {
        const int threshold = outer.draw(gs::integers<int>({1,40}));
        auto body = [=](hegel::TestCase& tc) {
            int x = tc.draw(gs::integers<int>({-100,100}));
            tc.assume(x%2 == 0);
            if (x >= threshold) throw Threshold{x};
        };
        try {
            hegel::test(body, {.test_cases = 100, .seed = 42});
            assert(false);
        } catch (const Threshold& failure) {
            assert(failure.value == threshold + threshold%2);
            auto blob = hegel::detail::integer_blob(failure.value);
            expect<Threshold>([&] { hegel::test(body, {}, {blob}); });
        }
    }, {.test_cases = 64, .seed = 729});
    // Positive and reflected coordinates must translate back to actual
    // values before the user callback sees a candidate.
    for (int sign : {-1,1}) {
        std::vector<int> calls;
        try {
            hegel::test([&](hegel::TestCase& tc) {
                int x = tc.draw(gs::integers<int>({sign < 0 ? -100 : 10, sign < 0 ? -10 : 100}));
                calls.push_back(x);
                if (35 <= sign*x && sign*x <= 70) throw Threshold{x};
            }, {.test_cases = 64, .seed = 42});
            assert(false);
        } catch (const Threshold& failure) {
            assert(failure.value == sign*35);
            assert(calls.back() == failure.value);
            if (sign < 0)
                assert(std::find(calls.begin(),calls.end(),-28) == calls.end());
        }
    }
    std::vector<int> signed_calls;
    try {
        hegel::test([&](hegel::TestCase& tc) {
            int x = tc.draw(gs::integers<int>({-2,2}));
            signed_calls.push_back(x);
            if (x < 0) throw Threshold{x};
        }, {.test_cases = 3, .seed = 10913482489346013613ULL});
        assert(false);
    } catch (const Threshold& failure) {
        assert(failure.value == -1);
        assert((signed_calls == std::vector<int>{0,2,-2,-2,-2,-2,-2,-2,0,2,1,-1,-1}));
    }
    std::vector<std::array<int64_t,3>> triples;
    hegel::test([&](hegel::TestCase& tc) {
        auto a = tc.draw(gs::integers<>());
        auto b = tc.draw(gs::integers<>());
        auto c = tc.draw(gs::integers<>({std::min(a,b),std::max(a,b)}));
        triples.push_back({a,b,c});
    }, {.test_cases = 13, .seed = 42});
    assert((triples[9] == std::array<int64_t,3>{291515283,4822,16411}));
    assert((triples[10] == std::array<int64_t,3>{4822,4822,4822}));
    assert((triples[11] == std::array<int64_t,3>{291515283,291515283,291515283}));
    assert((triples[12] == std::array<int64_t,3>{10495,-63,928}));
    // A proposal may repair the old simplest or unit value. The same
    // mismatched input is never accepted by strict replay.
    for (int old : {0,3}) {
        hegel::detail::Tape tape{hegel::detail::Wide(old)};
        std::vector<hegel::Choice> source{hegel::IntegerChoice{0,5,old}};
        auto changed = gs::integers<int>({10,20});
        hegel::TestCase proposal(std::nullopt,&tape,&source);
        assert(proposal.draw(changed) == (old == 0 ? 10 : 11));
        hegel::TestCase strict(std::nullopt,&tape);
        expect<std::invalid_argument>([&] { strict.draw(changed); });
    }
    auto mapped = gs::integers<int>({-100,100}).map([](int x) { return x*3; })
                                              .map([](int x) { return x+1; });
    auto mapped_body = [&](hegel::TestCase& tc) {
        int value = tc.draw(mapped);
        auto raw = std::get<hegel::IntegerChoice>(tc.choices().at(0)).value;
        assert(tc.choices().size() == 1 && raw*3+1 == value);
        if (value >= 31) throw Threshold{value};
    };
    for (const auto& blobs : {std::vector<std::string>{}, std::vector<std::string>{"AAEAAAAACgEAAAAK"}}) {
        try {
            hegel::test(mapped_body, {.test_cases = 32, .seed = 42}, blobs);
            assert(false);
        } catch (const Threshold& failure) {
            assert(failure.value == 31);
        }
    }
    int count = 0;
    hegel::test([&](hegel::TestCase& tc) {
        auto text = tc.draw(gs::weighted_booleans(1).map([](bool b) { return b ? "yes" : "no"; }));
        assert(std::string(text) == "yes");
        ++count;
    }, {.test_cases = 3, .seed = 2});
    assert(count == 3);
    auto items = gs::integers<int>({-3,3});
    hegel::test([&](hegel::TestCase& tc) {
        auto xs = tc.draw(gs::vectors(items,{.min_size=2,.max_size=8,.unique=true}));
        assert(xs.size() >= 2 && xs.size() <= 7);
        assert(std::set<int>(xs.begin(),xs.end()).size() == xs.size());
    }, {.test_cases=64,.seed=42});
    hegel::test([&](hegel::TestCase& tc) {
        auto xs = tc.draw(gs::sets(items,{.min_size=1,.max_size=10}));
        assert(!xs.empty() && xs.size() <= 7);
    }, {.test_cases=64,.seed=42});
    hegel::test([&](hegel::TestCase& tc) {
        auto flags = tc.draw(gs::vectors(gs::booleans(),{.min_size=4,.max_size=4}));
        assert(flags.size() == 4 && tc.choices().size() == 4);
    }, {.test_cases=32,.seed=42});
    expect<std::invalid_argument>([&] { gs::vectors(items,{.min_size=3,.max_size=1}); });
    expect<hegel::FailedHealthCheck>([&] {
        hegel::test([](hegel::TestCase& tc) {
            tc.draw(gs::vectors(gs::integers<int>({0,0}),{.min_size=2,.max_size=2,.unique=true}));
        }, {.seed=42});
    });
    const std::string pair_blob = "AXicY2VgYGBkZOBiBNNwBgMAAe4AIw==";
    assert(hegel::detail::blob(hegel::detail::vector_tape({1,1})) == pair_blob);
    expect<Failure>([&] {
        hegel::test([](hegel::TestCase& tc) {
            auto xs = tc.draw(gs::vectors(gs::integers<int>({0,1}),{.max_size=2}));
            if (xs == std::vector<int>{1,1}) throw Failure{};
        }, {}, {pair_blob});
    });
    struct SumFailure { std::vector<int> values; };
    auto pair_sum = [](hegel::TestCase& tc) {
        auto xs = tc.draw(gs::vectors(gs::integers<int>({0,9}),{.min_size=2,.max_size=2}));
        if (xs[0]+xs[1] >= 12) throw SumFailure{xs};
    };
    for (uint64_t seed = 0; seed <= 16; ++seed) {
        std::vector<std::string> blobs;
        if (!seed) blobs.emplace_back("AAIAAAAACgEAAAADAAoBAAAACQ==");
        try {
            hegel::test(pair_sum,{.test_cases=128,.seed=seed},blobs);
            assert(false);
        } catch (const SumFailure& failure) {
            assert((failure.values == std::vector<int>{3,9}));
        }
    }
    // F163. A successful transfer moves ahead of formerly idle passes.
    {
        auto required = [](hegel::TestCase& tc) {
            auto xs = tc.draw(gs::vectors(gs::integers<int>({0,3}),{.min_size=3,.max_size=5}));
            int sum = 0;
            for (int x : xs) sum += x;
            if (sum >= 9) throw SumFailure{xs};
        };
        const std::vector<hegel::detail::Values> expected{
            {3,0,3},{3,1,3},{3,3,0},{3,3,1},{3,3,2},{1,1,1}};
        size_t calls = 0;
        auto observe = [&](const hegel::TestCase& tc, std::string phase,
                           hegel::detail::Status, bool accepted) {
            ++calls;
            if (calls == 131) assert(accepted);
            if (calls >= 132 && calls <= 137) {
                assert(phase == "shrink");
                assert(tc.consumed() == hegel::detail::vector_tape(expected[calls-132]));
            }
        };
        expect<SumFailure>([&] {
            hegel::detail::run(required,{.test_cases=3,.seed=1451900},observe);
        });
        assert(calls == 198);
    }
    // F159. Each of three distinct cuts retries the same incomplete tape.
    for (int threshold : {1,2}) {
        auto required = [&](hegel::TestCase& tc) {
            auto xs = tc.draw(gs::vectors(gs::integers<int>({0,2}),{.min_size=3,.max_size=4}));
            int total = 0;
            for (auto x : xs) total += x;
            if (total >= threshold) throw SumFailure{xs};
        };
        size_t calls = 0;
        auto observe = [&](const hegel::TestCase& tc, std::string phase,
                           hegel::detail::Status status, bool accepted) {
            ++calls;
            if (calls >= 2 && calls <= 6) assert(phase == "unreported");
            if (calls >= 37 && calls <= 39) {
                using hegel::detail::Wide;
                assert(phase == "shrink" && status == hegel::detail::Status::reject && !accepted);
                assert((tc.consumed() == hegel::detail::Tape{true,Wide(0),true,Wide(2),true}));
            }
        };
        try {
            hegel::detail::run(required,{.test_cases=1,.seed=1451875},observe);
            assert(false);
        } catch (const SumFailure& failure) {
            assert((failure.values == std::vector<int>{0,0,threshold}));
        }
        assert(calls == (threshold == 1 ? 58 : 63));
    }
    auto sum_body = [](hegel::TestCase& tc) {
        auto xs = tc.draw(gs::vectors(gs::integers<int>({0,7}),{.max_size=3}));
        int total = 0;
        for (auto x : xs) total += x;
        if (total >= 6) throw SumFailure{xs};
    };
    for (auto blobs : {std::vector<std::string>{},std::vector<std::string>{"AAMAAAABAQAKAQAAAAYBAA=="}}) {
        try {
            hegel::test(sum_body,{.test_cases=1,.seed=18012348902572729743ULL},blobs);
            assert(false);
        } catch (const SumFailure& failure) {
            assert((failure.values == std::vector<int>{6}));
        }
    }
    expect<std::invalid_argument>([&] {
        hegel::test(sum_body, {}, {hegel::detail::blob({true,hegel::detail::Wide(6)})});
    });
    int rejected = 0;
    auto impossible = [&](hegel::TestCase& tc) {
        ++rejected;
        tc.assume(tc.draw(gs::integers<int>({1,10})) == 0);
    };
    expect<hegel::FailedHealthCheck>([&] { hegel::test(impossible, {.seed = 42}); });
    assert(rejected == 50);
    rejected = 0;
    expect<hegel::Unsatisfiable>([&] {
        hegel::test(impossible, {.seed = 42, .suppress_health_check = {hegel::HealthCheck::FilterTooMuch}});
    });
    assert(rejected == 459);
}
