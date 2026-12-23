#include <hegel/hegel.h>
#include "json.hpp"
#include <filesystem>
#include <fstream>
#include <iostream>
#include <iomanip>
#include <sstream>

using json = nlohmann::json;
namespace gs = hegel::generators;
namespace fs = std::filesystem;
namespace engine = hegel;
#include "worker_codec.h"

bool supported(const json& p);
bool composable(const json& p) {
    auto& k = p.at("kind");
    if (k=="float" || k=="binary" || k=="text") return supported(p);
    if (k=="sequence") return p.size()==4 && composable(p.at("element"));
    if (k=="branch" || k=="tuple") {
        auto& parts = p.at("parts");
        return p.size()==2 && parts.is_array() && (k=="tuple" || !parts.empty()) &&
               std::all_of(parts.begin(),parts.end(),composable);
    }
    return (k=="integer" && p.size()==3) || (k=="affine" && p.size()==5) ||
           (k=="boolean" && p.size()==1) || (k=="sample" && p.size()==2) ||
           (k=="constant" && p.size()==2);
}

bool supported(const json& p) {
    auto& k = p.at("kind");
    if (k == "counted") return counted_supported(p);
    if (k == "list" && p.contains("fail_at"))
        return p.size() == 6 && p.at("lo") == 0 &&
               (number(p.at("minimum")) < number(p.at("maximum")) ||
                (p.at("minimum") == 2 && p.at("maximum") == 2)) && bound(p.at("fail_at")) > 0;
    if (k == "list" || k == "unique" || k == "set") return p.size() == 5 && !p.contains("fail_at");
    if (k=="tree") return p.size()==5 && number(p.at("leaves"))>0 &&
        bound(p.at("hi")) <= INT64_MAX;
    if (k=="sequence" || k=="branch" || k=="tuple" || k=="sample" || k=="constant")
        return composable(p);
    if (k == "permutation" || k == "dict" || k == "subsequence")
        return p.at("values").is_array() && p.size() == (k == "permutation" ? 2u : 4u);
    if (k == "filter") return (p.size()==4 || (p.size()==5 && p.contains("suppress_filter"))) &&
        number(p.at("divisor")) > 0 && bound(p.at("hi")) <= INT64_MAX;
    if (k == "flatmap") return p.size()==3 && bound(p.at("lo")) >= 0 && bound(p.at("hi")) <= INT64_MAX;
    if (k == "float") return (p.at("width")==32 || p.at("width")==64) &&
        p.size() == 2u+p.contains("lo")+p.contains("hi");
    if (k == "characters")
        return p.size() == 6 && p.contains("codec") && p.contains("include_characters") &&
               p.contains("exclude_characters") && number(p.at("min_codepoint")) <= 0x10ffff &&
               number(p.at("max_codepoint")) <= 0x10ffff;
    if (k == "text")
        return p.size() == (p.contains("alphabet") ? 4 : 3) &&
               number(p.at("minimum")) <= number(p.at("maximum"));
    if (k == "binary")
        return p.size() == 3 && number(p.at("minimum")) <= number(p.at("maximum"));
    if (k == "ipv4") {
        if (p.size() == 1) return true;
        if (p.size() != 3 || !p.contains("base") || !p.contains("prefix")) return false;
        auto base = number(p.at("base")), prefix = number(p.at("prefix"));
        return base <= UINT32_MAX && prefix <= 32 && !(base & ((1ULL << (32-prefix))-1));
    }
    if (k == "ipv6") return p.size() == 2 && p.at("mixed").is_boolean();
    if (k == "uuid")
        return p.size() == 3 && number(p.at("version")) <= 5 && p.at("allow_nil").is_boolean()
               && (!p.at("allow_nil").get<bool>() || number(p.at("version")) == 0);
    if (k == "boolean") return p.size() == 1;
    if (k == "weighted") return p.size() == 2 && p.contains("p");
    if (k == "dependent") {
        if (p.size() != 3) return false;
    } else if (k != "integer" && k != "affine") return false;
    if (k == "affine" && (!p.contains("scale") || !p.contains("offset"))) return false;
    if (k == "integer" && (p.contains("scale") || p.contains("offset"))) return false;
    static const std::set<std::string> keys{"kind","lo","hi","fail_at","fail_through","multiple_of",
                                            "even_only","suppress_filter","scale","offset"};
    for (const auto& item : p.items()) if (!keys.contains(item.key())) return false;
    if (p.contains("multiple_of") && !bound(p.at("multiple_of"))) return false;
    if (needs_big(p)) return big_bound(p.at("lo")) <= big_bound(p.at("hi"));
    try {
        Wide lo = bound(p.at("lo")), hi = bound(p.at("hi"));
        return lo >= 0 || hi <= INT64_MAX;
    } catch (const std::exception&) { return false; }
}

Wide draw_integer(hegel::TestCase& tc, const json& p) {
    Wide lo = bound(p.at("lo")), hi = bound(p.at("hi"));
    if (p.at("kind") == "affine") {
        if (hi > INT64_MAX) throw std::invalid_argument("expected signed affine bounds");
        auto ints = gs::integers<int64_t>({int64_t(lo),int64_t(hi)});
        auto scale = bound(p.at("scale")), offset = bound(p.at("offset"));
        return tc.draw(ints.map([=](int64_t raw) {
            Wide x;
            if (__builtin_mul_overflow(scale,Wide(raw),&x) || __builtin_add_overflow(x,offset,&x) ||
                x < INT64_MIN || x > INT64_MAX) throw std::overflow_error("affine output outside int64");
            return x;
        }));
    }
    if (hi > INT64_MAX) return tc.draw(gs::integers<uint64_t>({uint64_t(lo),uint64_t(hi)}));
    return tc.draw(gs::integers<int64_t>({int64_t(lo),int64_t(hi)}));
}

template<class T> hegel::Labeled<json> float_generator(const json& p) {
    gs::FloatsParams<T> params;
    if (p.contains("lo")) params.min_value = p.at("lo").get<T>();
    if (p.contains("hi")) params.max_value = p.at("hi").get<T>();
    return {"float",[gen=gs::floats<T>(params)](hegel::TestCase& tc) {
        double value = tc.draw(gen);
        auto& x = std::get<hegel::FloatChoice>(tc.choices().back());
        // Python retains the binary64 NaN payload at width 32.
        if (std::isnan(value)) value = x.value;
        std::ostringstream bits;
        bits << std::hex << std::setw(16) << std::setfill('0') << std::bit_cast<uint64_t>(value);
        return json::array({"f64",bits.str()});
    }};
}

template<class T>
json dependent_run(const json& p, uint64_t seed, uint64_t budget) {
    auto ints = gs::integers<T>({T(bound(p.at("lo"))),T(bound(p.at("hi")))});
    auto trace = json::array();
    hegel::test([&](hegel::TestCase& tc) {
        auto a = tc.draw(ints);
        auto b = tc.draw(ints);
        auto c = tc.draw(gs::integers<T>({std::min(a,b),std::max(a,b)}));
        auto nodes = json::array();
        for (auto& n : tc.choices()) nodes.push_back(integer_node(std::get<hegel::IntegerChoice>(n)));
        trace.push_back({{"draws",json::array({encode(a),encode(b),encode(c)})},
                         {"verdict","pass"}, {"phase","generate"}, {"choice_nodes",nodes}});
    }, {.test_cases = budget, .seed = seed});
    return {{"trace",trace}, {"result",{{"status","pass"}}}};
}

Big scalar_value(hegel::TestCase& tc, const json& p) {
    if (needs_big(p)) return tc.draw(gs::big_integers(big_bound(p.at("lo")),big_bound(p.at("hi"))));
    return hegel::detail::big(draw_integer(tc,p));
}

json integer_run(const json& p, uint64_t seed, uint64_t budget) {
    using hegel::detail::Status;
    struct Failure { Big x; };
    auto trace = json::array();
    Big x;
    hegel::detail::Tape tape;
    auto body = [&](hegel::TestCase& tc) {
        x = scalar_value(tc,p);
        if (p.value("even_only",false)) tc.assume(x%2 == 0);
        if (p.contains("multiple_of")) tc.assume(x%big_bound(p.at("multiple_of")) == 0);
        if (p.contains("fail_at") && x >= big_bound(p.at("fail_at")) &&
            (!p.contains("fail_through") || x <= big_bound(p.at("fail_through"))))
            throw Failure{x};
    };
    auto observe = [&](const hegel::TestCase& tc, std::string phase, Status status, bool accepted) {
        if (phase == "final") tape = tc.consumed();
        auto verdict = status == Status::pass ? "pass" : status == Status::fail ? "fail" : "reject";
        trace.push_back({{"draws",json::array({encode_big(x)})}, {"verdict",verdict},
                         {"phase",phase}, {"choice_nodes",nodes_of(tc)}});
        if (phase == "unreported") trace.back()["choice_nodes"] = nullptr;
        if (phase == "shrink") trace.back()["accepted"] = accepted;
    };
    json result = {{"status","pass"}};
    hegel::Settings settings{.test_cases = budget, .seed = seed};
    if (p.value("suppress_filter",false)) settings.suppress_health_check = {hegel::HealthCheck::FilterTooMuch};
    try {
        hegel::detail::run(body,settings,observe);
    } catch (const Failure& failure) {
        result = {{"status","fail"}, {"draws",json::array({encode_big(failure.x)})},
                  {"blob",hegel::detail::blob(tape)}};
    } catch (const hegel::FailedHealthCheck&) {
        result = {{"status","health_check"}, {"check","filter_too_much"}};
    } catch (const hegel::Unsatisfiable&) {
        result = {{"status","unsatisfiable"}};
    }
    return {{"trace",trace}, {"result",result}};
}

gs::VectorsParams sizes(const json& p) {
    return {number(p.at("minimum")),number(p.at("maximum")),p.at("kind") == "unique" || p.at("kind") == "set"};
}

auto integer_vector(const json& p) {
    Wide lo = bound(p.at("lo")), hi = bound(p.at("hi"));
    if (hi > INT64_MAX) throw std::invalid_argument("expected signed vector bounds");
    return gs::vectors(gs::integers<int64_t>({int64_t(lo),int64_t(hi)}),sizes(p));
}

// Labels describe the generator structure independently of its values.
hegel::Labeled<json> compile(const json& p) {
    auto k = p.at("kind").get<std::string>();
    if (k=="sequence") {
        auto child = compile(p.at("element"));
        return {"sequence("+child.label+")",[g=gs::vectors(child,sizes(p))](auto& tc) {
            return json(tc.draw(g));
        }};
    }
    if (k=="branch" || k=="tuple") {
        std::vector<hegel::Labeled<json>> parts;
        std::string label = k;
        for (auto& part : p.at("parts")) {
            parts.push_back(compile(part));
            label += "("+parts.back().label+")";
        }
        return {label,[k,parts=std::move(parts)](auto& tc) {
            if (k=="branch") {
                auto index = tc.draw(gs::integers<size_t>({0,parts.size()-1}));
                return tc.draw(parts[index]);
            }
            auto result = json::array();
            for (auto& part : parts) result.push_back(tc.draw(part));
            return result;
        }};
    }
    if (k=="constant") return {k,[value=p.at("value")](auto&){ return value; }};
    if (k=="sample") {
        auto g = gs::sampled_from(p.at("values").get<std::vector<json>>());
        return {k,[g](auto& tc){ return tc.draw(g); }};
    }
    if (k=="boolean") return {k,[](auto& tc){ return json(tc.draw(gs::booleans())); }};
    if (needs_big(p)) {
        auto gen = gs::big_integers(big_bound(p.at("lo")),big_bound(p.at("hi")));
        return {k,[gen](auto& tc){return encode_big(tc.draw(gen));}};
    }
    if (k=="float") return p.at("width")==32 ? float_generator<float>(p) : float_generator<double>(p);
    if (k=="binary") {
        auto gen = gs::binary({number(p.at("minimum")),number(p.at("maximum"))});
        return {k,[gen](auto& tc){return json::array({"bytes",hegel::detail::base64(tc.draw(gen))});}};
    }
    if (k=="text") {
        gs::TextParams params{.min_size=number(p.at("minimum")),.max_size=number(p.at("maximum"))};
        if (p.contains("alphabet")) params.alphabet = p.at("alphabet").get<std::string>();
        return {k,[gen=gs::text(params)](auto& tc){return json(tc.draw(gen));}};
    }
    if (k=="integer") return {k,[p](auto& tc){ return encode(draw_integer(tc,p)); }};
    if (k=="affine") return {k,[p](auto& tc){
        return tc.span("integer",[&]{ return encode(draw_integer(tc,p)); });
    }};
    if (p.at("kind")=="tree") {
        auto leaf = compile({{"kind","integer"},{"lo",p.at("lo")},{"hi",p.at("hi")}});
        return gs::recursive(leaf,[](auto child) {
            return gs::tuples(child,child).map([](auto pair) {
                return json::array({std::get<0>(pair),std::get<1>(pair)});
            });
        },{number(p.at("depth")),number(p.at("leaves"))});
    }
    throw std::invalid_argument("unsupported child generator");
}

json vector_run(const json& p, uint64_t seed, uint64_t budget) {
    using hegel::detail::Status;
    auto trace = json::array();
    struct Failure {};
    hegel::detail::Tape failure_choices;
    json output;
    const bool counted = p.at("kind")=="counted";
    std::optional<hegel::Labeled<json>> composed;
    if (composable(p)) composed = compile(p);
    if (p.at("kind")=="tree") composed = compile(p);
    auto body = [&](hegel::TestCase& tc) {
        auto& k = p.at("kind");
        if (counted) {
            output = json::array();
            if (counted_failure(tc,p,output)) {
                failure_choices = tc.consumed();
                throw Failure{};
            }
        } else if (composed) {
            output = tc.draw(*composed);
        } else if (k == "filter" || k == "flatmap") {
            auto ints = gs::integers<int64_t>({int64_t(bound(p.at("lo"))),int64_t(bound(p.at("hi")))});
            if (k == "filter") {
                auto divisor = Wide(number(p.at("divisor")));
                output = encode(tc.draw(ints.filter([=](int64_t x){return x%divisor != 0;})));
            } else {
                output = tc.draw(ints.flat_map([](size_t n) {
                    return gs::vectors(gs::booleans(),{n,n}).map([=](auto flags) {
                        return json::array({n,flags});
                    });
                }));
            }
        } else if (k == "permutation" || k == "subsequence") {
            auto xs = p.at("values").get<std::vector<json>>();
            output = k == "permutation" ? tc.draw(gs::permutations(std::move(xs))) :
                     tc.draw(gs::subsequences(std::move(xs),{number(p.at("minimum")),number(p.at("maximum"))}));
        } else if (k == "dict") {
            auto keys = p.at("values").get<std::vector<std::string>>();
            output = json::object();
            tc.sample_indices(keys.size(),number(p.at("minimum")),number(p.at("maximum")),false,
                              [&](size_t i){ output[keys[i]]=tc.draw(gs::booleans()); });
        } else {
            auto vector = integer_vector(p);
            output = json::array();
            if (p.at("kind") == "set") {
                auto gen = gs::sets(vector.elements,{vector.params.min_size,vector.params.max_size});
                for (auto x : tc.draw(gen)) output.push_back(encode(x));
                output = json::array({"set",output});
            } else {
                auto xs = tc.draw(vector);
                Wide sum = 0;
                for (auto x : xs) {
                    output.push_back(encode(x));
                    sum += x;
                }
                if (p.contains("fail_at") && sum >= bound(p.at("fail_at"))) {
                    failure_choices = tc.consumed();
                    throw Failure{};
                }
            }
        }
    };
    auto observe = [&](const hegel::TestCase& tc, std::string phase, Status status, bool accepted) {
        bool interrupted = status == Status::reject && (!counted || output.empty());
        auto draws = counted ? (interrupted ? counted_values(tc) : output)
                             : (interrupted ? json::array() : json::array({output}));
        auto verdict = interrupted ? "interrupted" : status == Status::reject ? "reject" :
                       status == Status::fail ? "fail" : "pass";
        trace.push_back({{"draws",draws},{"phase",phase},{"verdict",verdict},
                         {"choice_nodes",nodes_of(tc)}});
        if (phase == "unreported") trace.back()["choice_nodes"] = nullptr;
        if (phase == "shrink") trace.back()["accepted"] = accepted;
    };
    json result = {{"status","pass"}};
    try {
        hegel::Settings settings{.test_cases=budget,.seed=seed};
        if (p.value("suppress_filter",false))
            settings.suppress_health_check.push_back(hegel::HealthCheck::FilterTooMuch);
        hegel::detail::run(body,settings,observe);
    } catch (const Failure&) {
        result = {{"status","fail"}, {"draws",counted ? output : json::array({output})},
                  {"blob",hegel::detail::blob(failure_choices)}};
    } catch (const hegel::FailedHealthCheck&) {
        result = {{"status","health_check"}, {"check","filter_too_much"}};
    } catch (const hegel::Unsatisfiable&) {
        result = {{"status","unsatisfiable"}};
    }
    return {{"trace",trace}, {"result",result}};
}

void replay_vector(const json& p, const json& result) {
    struct Failure { std::vector<int64_t> values; };
    try {
        hegel::test([&](hegel::TestCase& tc) {
            auto values = tc.draw(integer_vector(p));
            Wide sum = 0;
            for (auto x : values) sum += x;
            if (sum >= bound(p.at("fail_at"))) throw Failure{values};
        }, {}, {result.at("blob").get<std::string>()});
    } catch (const Failure& failure) {
        if (json::array({failure.values}) == result.at("draws")) return;
    }
    throw std::runtime_error("wrong vector failure replay");
}

json run(const json& program, uint64_t seed, uint64_t budget) {
    const auto& kind = program.at("kind");
    if (!supported(program)) throw std::invalid_argument("unsupported program");
    if (kind == "counted" || kind == "tree" || kind == "tuple" || kind == "branch" || kind == "sample" || kind == "constant" ||
        kind == "permutation" || kind == "subsequence" || kind == "dict" || kind == "filter" || kind == "flatmap" ||
        kind == "list" || kind == "sequence" || kind == "unique" || kind == "set")
        return vector_run(program,seed,budget);
    if (kind=="float" || kind=="text" || kind=="binary")
        return vector_run(program,seed,budget);
    if (kind == "characters") {
        auto gen = gs::characters({.codec=program.at("codec").get<std::string>(),
            .min_codepoint=program.at("min_codepoint").get<uint32_t>(),
            .max_codepoint=program.at("max_codepoint").get<uint32_t>(),
            .include_characters=program.at("include_characters").get<std::string>(),
            .exclude_characters=program.at("exclude_characters").get<std::string>()});
        auto trace = json::array();
        hegel::test([&](hegel::TestCase& tc) {
            auto value = tc.draw(gen);
            trace.push_back({{"draws",json::array({value})},{"verdict","pass"},
                             {"phase","generate"},{"choice_nodes",nodes_of(tc)}});
        }, {.test_cases=budget,.seed=seed});
        return {{"trace",trace}, {"result",{{"status","pass"}}}};
    }
    if (kind == "ipv4" || kind == "ipv6") {
        auto gen = kind == "ipv4" ? gs::ip_addresses({4}) :
                   program.at("mixed").get<bool>() ? gs::ip_addresses() : gs::ip_addresses({6});
        auto trace = json::array();
        hegel::test([&](hegel::TestCase& tc) {
            std::string value;
            if (program.contains("base")) {
                // The portable network filter is a single bounded integer.
                auto base = number(program.at("base"));
                auto last = base + (1ULL << (32-number(program.at("prefix"))))-1;
                value = hegel::detail::address_string(AF_INET,tc.draw(gs::integers<uint64_t>({base,last})));
            } else {
                value = tc.draw(gen);
                if (value.find(':') != std::string::npos) {
                    unsigned char bytes[16];
                    if (inet_pton(AF_INET6,value.c_str(),bytes) != 1) throw std::runtime_error("invalid IPv6");
                    value.clear();
                    for (auto b : bytes) {
                        value += "0123456789abcdef"[b >> 4];
                        value += "0123456789abcdef"[b & 15];
                    }
                }
            }
            trace.push_back({{"draws",json::array({value})}, {"verdict","pass"},
                             {"phase","generate"}, {"choice_nodes",nodes_of(tc)}});
        }, {.test_cases = budget, .seed = seed});
        return {{"trace",trace}, {"result",{{"status","pass"}}}};
    }
    if (kind == "uuid") {
        auto version = number(program.at("version"));
        auto gen = version ? gs::uuids({int(version)}) : gs::uuids();
        auto trace = json::array();
        hegel::test([&](hegel::TestCase& tc) {
            // The portable program also supports Python's optional nil branch.
            bool nil = program.at("allow_nil").get<bool>() && tc.draw(gs::weighted_booleans(0.1));
            std::string value = nil ? std::string(32,'0') : tc.draw(gen);
            std::erase(value,'-');
            trace.push_back({{"draws",json::array({value})}, {"verdict","pass"},
                             {"phase","generate"}, {"choice_nodes",nodes_of(tc)}});
        }, {.test_cases = budget, .seed = seed});
        return {{"trace",trace}, {"result",{{"status","pass"}}}};
    }
    if (kind == "dependent") {
        if (bound(program.at("hi")) > INT64_MAX) return dependent_run<uint64_t>(program,seed,budget);
        return dependent_run<int64_t>(program,seed,budget);
    }
    if (kind == "integer" || kind == "affine") return integer_run(program, seed, budget);
    const auto gen = kind == "boolean" ? gs::booleans() :
                     gs::weighted_booleans(program.at("p").get<double>());
    auto trace = json::array();
    hegel::test([&](hegel::TestCase& tc) {
        bool value = tc.draw(gen);
        auto node = std::get<hegel::BooleanChoice>(tc.choices().at(0));
        json choice = {{"type","boolean"}, {"value",node.value}, {"was_forced",node.forced},
                       {"constraints",{{"p",node.p}}}};
        trace.push_back({{"draws",json::array({value})}, {"verdict","pass"},
                         {"phase","generate"}, {"choice_nodes",json::array({choice})}});
    }, {.test_cases = budget, .seed = seed});
    return {{"trace",trace}, {"result",{{"status","pass"}}}};
}

void replay_integer(const json& p, const json& result) {
    struct Failure { Big x; };
    try {
        hegel::test([&](hegel::TestCase& tc) {
            Big x = scalar_value(tc,p);
            if (p.value("even_only",false) && x%2 != 0) return;
            if (p.contains("multiple_of") && x%big_bound(p.at("multiple_of")) != 0) return;
            if (x >= big_bound(p.at("fail_at")) &&
                (!p.contains("fail_through") || x <= big_bound(p.at("fail_through"))))
                throw Failure{x};
        }, {}, {result.at("blob").get<std::string>()});
    } catch (const Failure& failure) {
        if (json::array({encode_big(failure.x)}) == result.at("draws")) return;
    }
    throw std::runtime_error("wrong failure replay");
}

json replay_program(const json& p, const std::string& blob);

void verify(const fs::path& root) {
    size_t runs = 0, calls = 0, replays = 0;
    for (auto& entry : fs::recursive_directory_iterator(root)) {
        if (entry.path().extension() != ".json") continue;
        auto corpus = json::parse(std::ifstream(entry.path()));
        for (auto& item : corpus.at("runs")) {
            auto& p = item.at("program");
            if ((p.at("kind") == "integer" || p.at("kind") == "affine") && item.at("result").at("status") == "fail") {
                replay_integer(p,item.at("result"));
                ++replays;
            }
            if (p.at("kind") == "list" && item.at("result").at("status") == "fail") {
                replay_vector(p,item.at("result"));
                ++replays;
            }
            if (p.at("kind") == "counted" && item.at("result").at("status") == "fail") {
                const auto& blob = item.at("result").at("blob");
                auto replay = replay_program(p,blob.get<std::string>());
                if (replay.at("event")!=item.at("trace").back() || replay.at("blob")!=blob)
                    throw std::runtime_error("wrong counted replay");
                ++replays;
            }
            if (!supported(p))
                throw std::runtime_error(entry.path().string() + " unsupported program " + p.dump());
            auto actual = run(p, number(item.at("seed")),
                              item.value("budget", number(corpus.at("settings").at("test_cases"))));
            if (actual.at("trace") != item.at("trace") || actual.at("result") != item.at("result"))
                throw std::runtime_error(entry.path().string() + " mismatch " + p.dump());
            ++runs;
            calls += actual.at("trace").size();
        }
    }
    if (!runs) throw std::runtime_error("no matching fixtures");
    std::cout << runs << " runs, " << calls << " calls, "
              << replays << " failure replays\n";
}

json replay_program(const json& p, const std::string& blob) {
    bool list = p.at("kind")=="list";
    bool scalar = p.at("kind")=="integer" || p.at("kind")=="affine";
    bool counted = p.at("kind")=="counted";
    if (!list && ((!scalar && !counted && p.at("kind")!="tuple" && p.at("kind")!="tree") || !supported(p))) throw std::invalid_argument("unsupported replay");
    // Capture the completed callback before test() reports a stale failure.
    struct Replay { json event; std::string encoded; };
    try {
        hegel::test([&](hegel::TestCase& tc) {
            json draw;
            const char* verdict = "fail";
            if (counted) {
                if (!p.contains("fail_at")) return;
                if (!counted_failure(tc,p,draw)) verdict = "pass";
            } else if (list) {
                auto values = tc.draw(integer_vector(p));
                Wide total = 0;
                for (auto v : values) total += v;
                if (total < bound(p.at("fail_at"))) verdict = "pass";
                draw = values;
            } else if (scalar) {
                draw = tc.draw(compile(p));
                Big x = big_bound(draw);
                if (p.value("even_only",false) && x%2 != 0) return;
                if (p.contains("multiple_of")) {
                    auto divisor = big_bound(p.at("multiple_of"));
                    if (divisor == 0 || x%divisor != 0) return;
                }
                if (!p.contains("fail_at")) return;
                if (x < big_bound(p.at("fail_at")) ||
                    (p.contains("fail_through") && x > big_bound(p.at("fail_through")))) {
                    verdict = "pass";
                }
            } else draw = tc.draw(compile(p));
            throw Replay{{{"draws",counted ? draw : json::array({draw})},{"phase","final"},{"verdict",verdict},
                           {"choice_nodes",nodes_of(tc)}},hegel::detail::blob(tc.consumed())};
        }, {}, {blob});
    } catch (const hegel::detail::Rejected&) {
        throw std::runtime_error("replay rejected");
    } catch (const Replay& f) {
        return {{"event",f.event},{"blob",f.encoded}};
    }
    throw std::runtime_error("missing failure");
}

int main(int argc, char** argv) {
    if (argc == 2) {
        try {
            verify(argv[1]);
            return 0;
        } catch (const std::exception& error) {
            std::cerr << error.what() << '\n';
            return 1;
        }
    }
    for (std::string line; std::getline(std::cin,line);) {
        try {
            auto req = json::parse(line);
            auto op = req.value("op","run");
            if (op!="run" && op!="replay") throw std::invalid_argument("unsupported operation");
            auto result = op=="replay" ? replay_program(req.at("program"),req.at("blob").get<std::string>())
                : run(req.at("program"), number(req.at("seed")), number(req.at("budget")));
            std::cout << result.dump() << std::endl;
        } catch (const std::exception& error) {
            std::cout << json{{"error",error.what()}}.dump() << std::endl;
        }
    }
}
