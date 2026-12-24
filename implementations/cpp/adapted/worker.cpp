#include <hegel/hegel.h>
#include "json.hpp"
#include <iostream>
#include <filesystem>
#include <fstream>
#include <iomanip>
#include <sstream>
using json = nlohmann::json;
namespace engine = aufheben_cpp;
namespace gs = hegel::generators;
#include "../worker_codec.h"

namespace {
struct Failure {};

template<class T> auto float_generator(const json& p) {
    gs::FloatsParams<T> options{};
    if (p.value("lo_open", false)) options.min_value_exclusive = p.at("lo").get<T>();
    else if (p.contains("lo")) options.min_value = p.at("lo").get<T>();
    if (p.value("hi_open", false)) options.max_value_exclusive = p.at("hi").get<T>();
    else if (p.contains("hi")) options.max_value = p.at("hi").get<T>();
    return gs::floats<T>(options);
}

json encode_drawn_float(const hegel::TestCase& tc, double x) {
    if (std::isnan(x)) x = std::get<engine::FloatChoice>(tc.state().choices().back()).value;
    std::ostringstream bits;
    bits << std::hex << std::setw(16) << std::setfill('0') << std::bit_cast<uint64_t>(x);
    return json::array({"f64",bits.str()});
}

template<class T> void integral(const hegel::TestCase& tc, const json& p, json& draws) {
    auto ints = gs::integers<T>({T(bound(p.at("lo"))), T(bound(p.at("hi")))});
    Big value;
    if (p.at("kind") == "affine") {
        value = tc.draw(affine(ints,p));
    } else value = tc.draw(ints);
    draws = json::array({encode_big(value)});
    if (p.value("even_only",false)) tc.assume(value % 2 == 0);
    if (p.contains("multiple_of")) {
        auto divisor = big_bound(p.at("multiple_of"));
        if (!divisor) throw std::invalid_argument("invalid divisor");
        tc.assume(value % divisor == 0);
    }
    if (p.contains("fail_at") && value >= big_bound(p.at("fail_at")) &&
        (!p.contains("fail_through") || value <= big_bound(p.at("fail_through")))) throw Failure{};
}

bool unsigned_bounds(const json& p) {
    Big lo = big_bound(p.at("lo")), hi = big_bound(p.at("hi"));
    if (lo > hi || lo < INT64_MIN || hi > UINT64_MAX || (hi > INT64_MAX && lo < 0))
        throw std::invalid_argument("unsupported integer bounds");
    return hi > INT64_MAX;
}

bool collection_program(const json& k) {
    return k=="list" || k=="unique" || k=="set" || k=="permutation" ||
           k=="subsequence" || k=="dict" || k=="filter" || k=="flatmap";
}

void draw_collection(const hegel::TestCase& tc,const json& p,json& draws) {
    const auto& k = p.at("kind");
    if (k=="dict") {
        draws.push_back(tc.draw_silent(gs::maps(p.at("values").get<std::vector<std::string>>(),
            gs::booleans(), {number(p.at("minimum")),number(p.at("maximum"))})));
        return;
    }
    if (k=="permutation" || k=="subsequence") {
        auto items=p.at("values").get<std::vector<json>>();
        if (k=="permutation") draws.push_back(tc.draw_silent(gs::permutations(std::move(items))));
        else draws.push_back(tc.draw_silent(gs::subsequences(std::move(items),
            {number(p.at("minimum")),number(p.at("maximum"))})));
        return;
    }
    auto lo=bound(p.at("lo")), hi=bound(p.at("hi"));
    if (lo<INT64_MIN || hi>INT64_MAX || lo>hi) throw std::invalid_argument("unsupported collection bounds");
    auto ints=gs::integers<int64_t>({int64_t(lo),int64_t(hi)});
    if (k=="filter") {
        auto divisor=Wide(number(p.at("divisor")));
        if (!divisor) throw std::invalid_argument("invalid divisor");
        draws.push_back(encode(tc.draw(ints.filter([=](int64_t x){return x%divisor!=0;}))));
        return;
    }
    if (k=="flatmap") {
        if (lo<0) throw std::invalid_argument("negative length");
        auto flags=ints.flat_map([](int64_t n){
            return gs::vectors(gs::booleans(),{size_t(n),size_t(n)}).map([n](auto xs){
                return json::array({n,xs});
            });
        });
        draws.push_back(tc.draw_silent(flags));
        return;
    }
    auto low=number(p.at("minimum")), high=number(p.at("maximum"));
    json values=json::array();
    if (k=="set") {
        for (auto x:tc.draw(gs::sets(ints,{low,high}))) values.push_back(encode(x));
        draws.push_back(json::array({"set",values}));
        return;
    }
    Wide sum=0;
    for (auto x:tc.draw(gs::vectors(ints,{low,high,k=="unique"}))) {
        values.push_back(encode(x));
        sum+=x;
    }
    draws.push_back(std::move(values));
    if (k=="list") tc.assume(list_admitted(p,sum));
    if (list_failure(p,sum)) throw Failure{};
}

void validate(const json& p, bool child = false, bool replay = false) {
    const auto& kind = p.at("kind");
    if (kind=="binary" || kind=="text") {
        if (p.size()!=(kind=="text" && p.contains("alphabet") ? 4 : 3) ||
            number(p.at("minimum"))>number(p.at("maximum"))) throw std::invalid_argument("invalid size");
        return;
    }
    if (!child && kind=="characters" && p.size()==6 &&
        number(p.at("min_codepoint"))<=0x10ffff && number(p.at("max_codepoint"))<=0x10ffff) return;
    if (!child && kind=="ipv4") {
        if (p.size()==1) return;
        auto base=number(p.at("base")),prefix=number(p.at("prefix"));
        if (p.size()==3 && base<=UINT32_MAX && prefix<=32 && !(base & ((1ULL<<(32-prefix))-1))) return;
    }
    if (!child && kind=="ipv6" && p.size()==2 && p.at("mixed").is_boolean()) return;
    if (!child && kind=="uuid" && p.size()==3 && number(p.at("version"))<=5 &&
        (!p.at("allow_nil").get<bool>() || !number(p.at("version")))) return;
    if (!child && (kind=="counted" || kind=="counted-sum") && counted_supported(p,replay)) return;
    if (!child && collection_program(kind)) return;
    if (!child && kind=="tree" && p.size()==5) {
        validate({{"kind","integer"},{"lo",p.at("lo")},{"hi",p.at("hi")}},true);
        return;
    }
    if (kind=="sequence" && p.size()==4) {
        validate(p.at("element"),true);
    } else if ((kind=="tuple" || kind=="branch") && p.size()==2 && p.at("parts").is_array()) {
        for (const auto& part : p.at("parts")) validate(part,true);
    } else if ((kind == "integer" && (!child || p.size()==3)) ||
               (kind == "affine" && (!child || p.size()==5)) ||
               (kind == "dependent" && !child)) {
        if (kind=="dependent" && p.contains("multiple_of") && big_bound(p.at("multiple_of"))<=0)
            throw std::invalid_argument("invalid divisor");
        if (!needs_big(p)) unsigned_bounds(p);
    } else if (kind != "boolean" && kind != "weighted" && kind != "float" &&
               kind != "constant" && kind != "sample") {
        throw std::invalid_argument("unsupported program");
    }
}

// Project typed generators onto the wire format without introducing a
// map span. Only the generator itself should participate in mutations.
using Handle = gs::AnyGenerator<json>;
class WireGenerator final : public gs::IGenerator<json> {
    uint64_t id;
    std::function<json(const hegel::TestCase&)> draw;
public:
    WireGenerator(uint64_t label, std::function<json(const hegel::TestCase&)> f)
        : id(label), draw(std::move(f)) {}
    uint64_t label() const override { return id; }
    json do_draw(const hegel::TestCase& tc) const override { return draw(tc); }
};

template<class G> Handle project(G gen) {
    return new WireGenerator(gen.label(), [gen](const hegel::TestCase& tc) -> json {
        using T=typename G::value_type;
        if constexpr (std::is_same_v<T,Big>) return encode_big(gen.do_draw(tc));
        else if constexpr (std::is_floating_point_v<T>) return encode_drawn_float(tc,gen.do_draw(tc));
        else if constexpr (std::is_integral_v<T> && !std::is_same_v<T,bool>)
            return encode(gen.do_draw(tc));
        else return gen.do_draw(tc);
    });
}

template<class T> Handle compiled_integer(const json& p) {
    auto gen=gs::integers<T>({T(bound(p.at("lo"))),T(bound(p.at("hi")))});
    if (p.at("kind")=="integer") return project(gen);
    return project(affine(gen,p));
}

Handle compile(const json& p) {
    const auto& kind=p.at("kind");
    if (kind=="binary") {
        auto bytes=gs::binary({number(p.at("minimum")),number(p.at("maximum"))});
        return new WireGenerator(bytes.label(),[bytes](const hegel::TestCase& tc) {
            return json::array({"bytes",engine::detail::base64(bytes.do_draw(tc))});
        });
    }
    if (kind=="text") {
        gs::TextParams params{.min_size=number(p.at("minimum")),.max_size=number(p.at("maximum"))};
        if (p.contains("alphabet")) params.alphabet=p.at("alphabet").get<std::string>();
        return project(gs::text(params));
    }
    if (kind=="characters") {
        return project(gs::characters({.codec=p.at("codec").get<std::string>(),
            .min_codepoint=p.at("min_codepoint").get<uint32_t>(),
            .max_codepoint=p.at("max_codepoint").get<uint32_t>(),
            .include_characters=p.at("include_characters").get<std::string>(),
            .exclude_characters=p.at("exclude_characters").get<std::string>()}));
    }
    if (kind=="tree") {
        auto leaf=compile({{"kind","integer"},{"lo",p.at("lo")},{"hi",p.at("hi")}});
        return gs::recursive(leaf,[](auto child) {
            // Preserve the tuple span. Implicit JSON conversion treats a pair
            // of tagged integers as key/value entries and drops one leaf.
            auto pair=gs::tuples(child,child);
            return Handle(new WireGenerator(pair.label(),[pair](const hegel::TestCase& tc) {
                auto [left,right]=pair.do_draw(tc);
                auto result=json::array();
                result.push_back(std::move(left));
                result.push_back(std::move(right));
                return result;
            }));
        },{number(p.at("depth")),number(p.at("leaves"))});
    }
    if (kind=="sequence") {
        auto elements=compile(p.at("element"));
        return project(gs::vectors(elements,{number(p.at("minimum")),number(p.at("maximum"))}));
    }
    if (kind=="branch" || kind=="tuple") {
        std::vector<Handle> parts;
        for (const auto& part:p.at("parts")) parts.push_back(compile(part));
        if (kind=="branch") return gs::one_of<json>(std::move(parts));
        // The wire tuple has runtime arity. Preserve the adapted tuples()
        // label and draw each member through its public generator handle.
        namespace hi=hegel::internal;
        std::vector<uint64_t> labels{hi::label(hi::LabelName::Tuples)};
        for (const auto& part:parts) labels.push_back(part.label());
        return new WireGenerator(hi::combine_labels(labels),[parts=std::move(parts)](const hegel::TestCase& tc) {
            auto result=json::array();
            for (const auto& part:parts) result.push_back(tc.draw_silent(part));
            return result;
        });
    }
    if (kind=="sample") return gs::sampled_from(p.at("values").get<std::vector<json>>());
    if (kind=="constant") return gs::just(p.at("value"));
    if (kind=="boolean") return project(gs::booleans());
    if (kind=="weighted") return project(gs::weighted_booleans(p.at("p").get<double>()));
    if (kind=="float") return p.at("width")==32 ? project(float_generator<float>(p))
                                                : project(float_generator<double>(p));
    if (needs_big(p)) {
        auto gen = gs::big_integers(big_bound(p.at("lo")),big_bound(p.at("hi")));
        if (kind=="affine") return project(affine(gen,p));
        return project(gen);
    }
    return unsigned_bounds(p) ? compiled_integer<uint64_t>(p) : compiled_integer<int64_t>(p);
}

void draw_program(const hegel::TestCase& tc, const json& p, json& draws) {
    const auto& kind = p.at("kind");
    if (kind=="counted" || kind=="counted-sum") {
        if (counted_failure(tc,p,draws)) throw Failure{};
    } else if (address_program(kind)) {
        draws.push_back(draw_address(tc,p));
    } else if (collection_program(kind)) {
        draw_collection(tc,p,draws);
    } else if (kind == "constant") {
        draws.push_back(tc.draw_silent(gs::just(p.at("value"))));
    } else if (kind == "sample") {
        draws.push_back(tc.draw_silent(gs::sampled_from(p.at("values").get<std::vector<json>>())));
    } else if (kind == "float") {
        draws.push_back(tc.draw_silent(compile(p)));
    } else if (kind == "boolean" || kind == "weighted") {
        draws.push_back(tc.draw(kind == "boolean" ? gs::booleans() :
                                gs::weighted_booleans(p.at("p").get<double>())));
    } else if (kind == "dependent") {
        if (dependent_failure(tc,p,draws)) throw Failure{};
    } else if (needs_big(p)) {
        Big x = draw_big_scalar(tc,p);
        draws.push_back(encode_big(x));
        if (p.value("even_only",false)) tc.assume(x%2 == 0);
        if (p.contains("multiple_of")) {
            Big divisor = big_bound(p.at("multiple_of"));
            if (!divisor) throw std::invalid_argument("invalid divisor");
            tc.assume(x%divisor == 0);
        }
        if (p.contains("fail_at") && x >= big_bound(p.at("fail_at")) &&
            (!p.contains("fail_through") || x <= big_bound(p.at("fail_through")))) throw Failure{};
    } else if (unsigned_bounds(p)) {
        integral<uint64_t>(tc,p,draws);
    } else {
        integral<int64_t>(tc,p,draws);
    }
}

json execute(const json& request) {
    using engine::detail::Status;
    const auto& p = request.at("program");
    if (p.at("kind")=="streams") {
        if (request.value("op","run")=="replay")
            return stream_program(p,0,0,request.at("blob").get<std::string>());
        return stream_program(p,number(request.at("seed")),number(request.at("budget")));
    }
    bool replay = request.value("op","run")=="replay";
    bool tuple = p.at("kind")=="tuple";
    if (tuple && replay) validate(tuple_generator(p),false,true);
    else validate(p,false,replay);
    std::optional<Handle> composite;
    if (p.at("kind")=="tuple" || p.at("kind")=="branch" || p.at("kind")=="sequence" || p.at("kind")=="tree" ||
        p.at("kind")=="text" || p.at("kind")=="binary" || p.at("kind")=="characters")
        composite=compile(p);
    json draws, trace = json::array(), result = {{"status","pass"}};
    auto property = [&](hegel::TestCase& tc) {
        draws = json::array();
        if (composite) draws.push_back(tc.draw_silent(*composite));
        else draw_program(tc,p,draws);
    };
    if (request.value("op","run") == "replay") {
        // Preserve the consumed prefix even when a changed predicate passes.
        // Public hegel::test still reports a stale failure on a normal return.
        struct Replay { json event; std::string blob; };
        try {
            hegel::test([&](hegel::TestCase& tc) {
                bool failed = p.at("kind")=="tree" || address_program(p.at("kind")) ||
                    p.at("kind")=="text" || p.at("kind")=="binary" || p.at("kind")=="characters" || p.at("kind")=="float";
                bool rejected = false;
                try { property(tc); }
                catch (const Failure&) { failed = true; }
                catch (const engine::detail::Rejected&) {
                    bool complete = (p.at("kind")=="dependent" && draws.size()==3) ||
                                    (p.at("kind")=="list" && draws.size()==1);
                    if (!complete || !request.value("observe_rejection",false)) throw;
                    rejected = true;
                }
                if (tuple) failed = tuple_failure(p,draws.at(0));
                if (p.at("kind")=="float" && p.contains("fail_at")) {
                    // The callback can have a different sign from its raw tape choice.
                    const auto word = std::stoull(draws.at(0).at(1).get<std::string>(), nullptr, 16);
                    const double x = std::bit_cast<double>(static_cast<uint64_t>(word));
                    failed = p.at("fail_at").get<double>() <= x &&
                        (!p.contains("fail_through") || x <= p.at("fail_through").get<double>());
                }
                bool inspect = tuple || p.at("kind") == "float" || p.at("kind") == "dependent" || p.at("kind") == "counted" || p.at("kind") == "counted-sum" || p.at("kind") == "list" || p.at("kind") == "integer" || p.at("kind") == "affine";
                if (!failed && (!inspect || !p.contains("fail_at"))) return;
                throw Replay{{{"phase","final"},{"verdict",rejected ? "reject" : failed ? "fail" : "pass"},{"draws",draws},
                              {"choice_nodes",nodes_of(tc.state())}},
                             engine::detail::blob(tc.state().consumed())};
            }, {}, {request.at("blob").get<std::string>()});
        } catch (const Replay& r) { return {{"event",r.event},{"blob",r.blob}}; }
        catch (const engine::detail::Rejected&) { throw std::runtime_error("replay rejected"); }
        throw std::runtime_error("missing failure");
    }
    hegel::Settings settings{.test_cases=number(request.at("budget")),.seed=number(request.at("seed"))};
    if (p.at("kind")=="counted-sum") {
        settings.shrink_counted = shrink_total(p,settings.test_cases);
        settings.unit_total = p.at("fail_at")==1;
    }
    if (p.value("suppress_filter",false)) settings.suppress_health_check = {hegel::HealthCheck::FilterTooMuch};
    auto body = [&](engine::TestCase& state) {
        hegel::TestCase tc(state);
        property(tc);
    };
    auto observe = [&](const engine::TestCase& state,std::string phase,Status status,bool accepted) {
        auto verdict = status==Status::pass ? "pass" : status==Status::reject ? (draws.empty() ? "interrupted" : "reject") : "fail";
        if ((p.at("kind")=="counted" || p.at("kind")=="counted-sum") && draws.empty()) draws = counted_values(state);
        trace.push_back({{"phase",phase},{"verdict",verdict},{"draws",draws},
                         {"choice_nodes",phase=="unreported" ? json(nullptr) : nodes_of(state)}});
        if (phase=="shrink") trace.back()["accepted"] = accepted;
        if (phase=="final") result = {{"status","fail"},{"draws",draws},{"blob",engine::detail::blob(state.consumed())}};
    };
    try { engine::detail::run(body,settings,observe); }
    catch (const Failure&) { if (result.at("status")!="fail") throw std::runtime_error("missing final case"); }
    catch (const engine::FailedHealthCheck&) { result = {{"status","health_check"},{"check","filter_too_much"}}; }
    catch (const engine::Unsatisfiable&) { result = {{"status","unsatisfiable"}}; }
    return {{"trace",trace},{"result",result}};
}
}

void verify_corpus(const std::filesystem::path& root) {
    size_t runs=0,calls=0,replays=0;
    for (const auto& entry:std::filesystem::recursive_directory_iterator(root)) {
        if (entry.path().extension()!=".json") continue;
        auto corpus=json::parse(std::ifstream(entry.path()));
        for (const auto& item:corpus.at("runs")) {
            const auto& p=item.at("program");
            auto budget=item.contains("budget") ? item.at("budget") : corpus.at("settings").at("test_cases");
            auto actual=execute({{"program",p},{"seed",item.at("seed")},{"budget",budget}});
            const auto& expected=item.at("result");
            if (actual.at("trace")!=item.at("trace") || actual.at("result")!=expected)
                throw std::runtime_error(entry.path().string()+" mismatch "+p.dump());
            ++runs;
            calls+=item.at("trace").size();
            if (expected.at("status")=="fail") {
                auto replay=execute({{"op","replay"},{"program",p},{"blob",expected.at("blob")}});
                if (replay.at("event")!=item.at("trace").back() || replay.at("blob")!=expected.at("blob"))
                    throw std::runtime_error("replay mismatch");
                ++replays;
            }
        }
    }
    if (!runs || !replays) throw std::runtime_error("empty corpus coverage");
    std::cout << runs << " runs, " << calls << " calls, " << replays
              << " replays\n";
}

int main(int argc,char** argv) {
    if (argc==2) {
        try { verify_corpus(argv[1]); return 0; }
        catch (const std::exception& e) { std::cerr << e.what() << '\n'; return 1; }
    }
    for (std::string line; std::getline(std::cin,line);) {
        try { std::cout << execute(json::parse(line)).dump() << std::endl; }
        catch (const std::exception& e) { std::cout << json{{"error",e.what()}}.dump() << std::endl; }
    }
}
