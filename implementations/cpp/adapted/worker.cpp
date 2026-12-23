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
    if (p.contains("lo")) options.min_value = p.at("lo").get<T>();
    if (p.contains("hi")) options.max_value = p.at("hi").get<T>();
    return gs::floats<T>(options);
}

json encode_drawn_float(const hegel::TestCase& tc, double x) {
    if (std::isnan(x)) x = std::get<engine::FloatChoice>(tc.state().choices().back()).value;
    std::ostringstream bits;
    bits << std::hex << std::setw(16) << std::setfill('0') << std::bit_cast<uint64_t>(x);
    return json::array({"f64",bits.str()});
}

template<class G> auto affine(G gen, const json& p) {
    auto scale=bound(p.at("scale")), offset=bound(p.at("offset"));
    return gen.map([=](auto raw) {
        Wide x;
        if (__builtin_mul_overflow(Wide(raw),scale,&x) ||
            __builtin_add_overflow(x,offset,&x) || x<INT64_MIN || x>INT64_MAX)
            throw std::overflow_error("unsupported affine range");
        return int64_t(x);
    });
}

template<class T> void integral(const hegel::TestCase& tc, const json& p, json& draws) {
    auto ints = gs::integers<T>({T(bound(p.at("lo"))), T(bound(p.at("hi")))});
    if (p.at("kind") == "dependent") {
        T a = tc.draw(ints), b = tc.draw(ints);
        T c = tc.draw(gs::integers<T>({std::min(a,b),std::max(a,b)}));
        draws = json::array({encode(a),encode(b),encode(c)});
        return;
    }
    Wide value;
    if (p.at("kind") == "affine") {
        value = tc.draw(affine(ints,p));
    } else value = tc.draw(ints);
    draws = json::array({encode(value)});
    if (p.value("even_only",false)) tc.assume(value % 2 == 0);
    if (p.contains("multiple_of")) {
        auto divisor = bound(p.at("multiple_of"));
        if (!divisor) throw std::invalid_argument("invalid divisor");
        tc.assume(value % divisor == 0);
    }
    if (p.contains("fail_at") && value >= bound(p.at("fail_at")) &&
        (!p.contains("fail_through") || value <= bound(p.at("fail_through")))) throw Failure{};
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
    if (p.contains("fail_at") && sum>=bound(p.at("fail_at")) &&
        (!p.contains("fail_through") || sum<=bound(p.at("fail_through")))) throw Failure{};
}

void validate(const json& p, bool child = false) {
    const auto& kind = p.at("kind");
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
    if (kind=="tree") {
        auto leaf=compile({{"kind","integer"},{"lo",p.at("lo")},{"hi",p.at("hi")}});
        return gs::recursive(leaf,[](auto child) {
            // Project directly. A map span would change later mutation proposals.
            return project(gs::tuples(child,child));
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
    if (needs_big(p)) return project(gs::big_integers(big_bound(p.at("lo")),big_bound(p.at("hi"))));
    return unsigned_bounds(p) ? compiled_integer<uint64_t>(p) : compiled_integer<int64_t>(p);
}

void draw_program(const hegel::TestCase& tc, const json& p, json& draws) {
    const auto& kind = p.at("kind");
    if (collection_program(kind)) {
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
    } else if (needs_big(p)) {
        Big x = tc.draw(gs::big_integers(big_bound(p.at("lo")),big_bound(p.at("hi"))));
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
    validate(p);
    std::optional<Handle> composite;
    if (p.at("kind")=="tuple" || p.at("kind")=="branch" || p.at("kind")=="sequence" || p.at("kind")=="tree")
        composite=compile(p);
    json draws, trace = json::array(), result = {{"status","pass"}};
    auto property = [&](hegel::TestCase& tc) {
        draws = json::array();
        if (composite) draws.push_back(tc.draw_silent(*composite));
        else draw_program(tc,p,draws);
    };
    if (request.value("op","run") == "replay") {
        // Preserve the consumed prefix even when the list threshold now passes.
        // Public hegel::test still reports a stale failure on a normal return.
        struct Replay { json event; std::string blob; };
        try {
            hegel::test([&](hegel::TestCase& tc) {
                bool failed = p.at("kind")=="tree";
                try { property(tc); }
                catch (const Failure&) { failed = true; }
                if (!failed && (p.at("kind") != "list" || !p.contains("fail_at"))) return;
                throw Replay{{{"phase","final"},{"verdict",failed ? "fail" : "pass"},{"draws",draws},
                              {"choice_nodes",nodes_of(tc.state())}},
                             engine::detail::blob(tc.state().consumed())};
            }, {}, {request.at("blob").get<std::string>()});
        } catch (const Replay& r) { return {{"event",r.event},{"blob",r.blob}}; }
        catch (const engine::detail::Rejected&) { throw std::runtime_error("replay rejected"); }
        throw std::runtime_error("missing failure");
    }
    hegel::Settings settings{.test_cases=number(request.at("budget")),.seed=number(request.at("seed"))};
    if (p.value("suppress_filter",false)) settings.suppress_health_check = {hegel::HealthCheck::FilterTooMuch};
    auto body = [&](engine::TestCase& state) {
        hegel::TestCase tc(state);
        property(tc);
    };
    auto observe = [&](const engine::TestCase& state,std::string phase,Status status,bool accepted) {
        auto verdict = status==Status::pass ? "pass" : status==Status::reject ? (draws.empty() ? "interrupted" : "reject") : "fail";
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

// Verify the supported frozen subset without using Python or libhegel.
// Reject unknown kinds even when the test directory contains valid cases.
bool in_scope(const json& p) {
    static const std::set<std::string> excluded={"uuid","text","binary",
        "ipv4","ipv6"};
    if (excluded.contains(p.at("kind").get<std::string>())) return false;
    if (p.at("kind")=="sequence") return in_scope(p.at("element"));
    if (p.at("kind")=="tuple" || p.at("kind")=="branch") {
        for (const auto& part : p.at("parts")) if (!in_scope(part)) return false;
    }
    return true;  // execute() rejects any unrecognized program.
}

void verify_corpus(const std::filesystem::path& root) {
    size_t runs=0,calls=0,replays=0,skipped=0;
    for (const auto& entry:std::filesystem::recursive_directory_iterator(root)) {
        if (entry.path().extension()!=".json") continue;
        auto corpus=json::parse(std::ifstream(entry.path()));
        for (const auto& item:corpus.at("runs")) {
            const auto& p=item.at("program");
            if (!in_scope(p)) {
                ++skipped;
                continue;
            }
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
              << " replays, " << skipped << " outside selection\n";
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
