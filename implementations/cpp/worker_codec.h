#pragma once
#include <compare>
// Shared by the two C++ JSON workers after selecting an engine namespace.
uint64_t number(const json& value) {
    if (value.is_number_unsigned()) return value.get<uint64_t>();
    if (value.is_array() && value.size() == 2 && value.at(0) == "integer") {
        auto s = value.at(1).get<std::string>();
        const auto n = std::stoull(s);
        if (n >= (1ULL << 63) && std::to_string(n) == s) return n;
    }
    throw std::invalid_argument("invalid unsigned integer");
}

using engine::detail::Wide;
Wide bound(const json& x) {
    if (x.is_number_unsigned()) return x.get<uint64_t>();
    if (x.is_number_integer()) return x.get<int64_t>();
    if (x == json::array({"integer","-9223372036854775808"})) return INT64_MIN;
    return number(x);
}

json encode(Wide x) {
    if (x == INT64_MIN) return json::array({"integer","-9223372036854775808"});
    if (x > INT64_MAX) {
        std::string decimal;
        while (x) {
            decimal += char('0'+x%10);
            x /= 10;
        }
        std::reverse(decimal.begin(),decimal.end());
        return json::array({"integer",decimal});
    }
    return int64_t(x);
}

using engine::detail::Big;
Big big_bound(const json& x) {
    if (!x.is_array()) return engine::detail::big(bound(x));
    if (x.size()!=2 || x[0]!="integer") throw std::invalid_argument("expected tagged integer");
    auto decimal = x[1].get<std::string>();
    Big v(decimal,10);
    if (v.get_str()!=decimal || (v>INT64_MIN && v<=INT64_MAX))
        throw std::invalid_argument("noncanonical integer");
    return v;
}

// Sum signed elements before testing the predicate. The total and divisor
// can both exceed the range accepted by the size and seed decoder.
bool list_admitted(const json& p, Wide sum) {
    if (p.value("even_only",false) && sum%2 != 0) return false;
    if (!p.contains("multiple_of")) return true;
    Big divisor = big_bound(p.at("multiple_of"));
    if (divisor <= 0) throw std::invalid_argument("invalid list divisor");
    return engine::detail::big(sum)%divisor == 0;
}

bool list_failure(const json& p, Wide sum) {
    if (!p.contains("fail_at")) return false;
    Big total = engine::detail::big(sum);
    return total >= big_bound(p.at("fail_at")) &&
           (!p.contains("fail_through") || total <= big_bound(p.at("fail_through")));
}

json encode_big(const Big& x) {
    if (x<=INT64_MIN || x>INT64_MAX) return json::array({"integer",x.get_str()});
    return x.get_si();
}

// Materialize the GMP expression before the raw draw goes out of scope.
// Only that underlying draw belongs in the choice tape.
template<class G> auto affine(G gen, const json& p) {
    auto scale = big_bound(p.at("scale")), offset = big_bound(p.at("offset"));
    return gen.map([=](auto raw) -> Big {
        if constexpr (std::is_same_v<decltype(raw),Big>) return raw*scale + offset;
        else return engine::detail::big(Wide(raw))*scale + offset;
    });
}

bool needs_big(const json& p) {
    if (p.at("kind")!="integer" && p.at("kind")!="dependent" && p.at("kind")!="affine") return false;
    Big lo=big_bound(p.at("lo")), hi=big_bound(p.at("hi"));
    return lo<INT64_MIN || hi>UINT64_MAX || (lo<0 && hi>INT64_MAX);
}

template<class Case>
Big draw_big_scalar(Case& tc, const json& p) {
    auto gen = gs::big_integers(big_bound(p.at("lo")),big_bound(p.at("hi")));
    if (p.at("kind")=="affine") return tc.draw(affine(gen,p));
    return tc.draw(gen);
}

// Check the wire argument before conversion to a typed public API bound.
template<class T> T float_endpoint(const json& endpoint) {
    double value = endpoint.get<double>();
    if (static_cast<double>(static_cast<T>(value)) != value)
        throw std::invalid_argument("inexact float endpoint");
    return static_cast<T>(value);
}

// Scalar floats and tuples both carry optional replay predicates.
// Validate the generator separately, retaining unknown fields for rejection.
json without_window(json p) {
    if (p.contains("fail_at")) {
        p.erase("fail_at");
        p.erase("fail_through");
    }
    return p;
}

// A NaN is unordered only when the matching prefix reaches that leaf.
std::partial_ordering tuple_order(const json& a, const json& b) {
    auto numeric = [](const json& x) -> Big {
        if (x.is_boolean()) return x.get<bool>() ? 1 : 0;
        return big_bound(x);
    };
    if (a.is_array() && a.size()==2 && a[0]=="f64") {
        auto word = std::stoull(a.at(1).get<std::string>(), nullptr, 16);
        auto x = std::bit_cast<double>(static_cast<uint64_t>(word));
        if (std::isnan(x)) return std::partial_ordering::unordered;
        if (b.is_number_float()) return x <=> b.get<double>();
        return 0 <=> mpz_cmp_d(numeric(b).get_mpz_t(), x);
    }
    if (a.is_array() && (a.empty() || a.at(0)!="integer")) {
        if (!b.is_array()) throw std::invalid_argument("expected tuple threshold");
        for (size_t i=0; i<std::min(a.size(),b.size()); ++i) {
            auto order = tuple_order(a.at(i),b.at(i));
            if (order != 0) return order;
        }
        return a.size() <=> b.size();
    }
    if (b.is_number_float()) return mpz_cmp_d(numeric(a).get_mpz_t(), b.get<double>()) <=> 0;
    return cmp(numeric(a),numeric(b)) <=> 0;
}

bool window_failure(const json& p, const json& draw) {
    return !p.contains("fail_at") || (tuple_order(draw,p.at("fail_at"))>=0 &&
        (!p.contains("fail_through") || tuple_order(draw,p.at("fail_through"))<=0));
}

// Keep all three draws in the same representation, even if the interval
// between the endpoints happens to fit in a native integer.
template<class Case>
json big_dependent(Case& tc, const json& p) {
    auto endpoints = gs::big_integers(big_bound(p.at("lo")), big_bound(p.at("hi")));
    Big a = tc.draw(endpoints);
    Big b = tc.draw(endpoints);
    Big c = tc.draw(gs::big_integers(std::min(a,b), std::max(a,b)));
    return json::array({encode_big(a),encode_big(b),encode_big(c)});
}

// Use the typed frontend for machine bounds on each path. Only the
// derived choice participates in filtering and failure comparisons.
template<class T, class Case>
json dependent_draws(Case& tc, const json& p) {
    auto ints = gs::integers<T>({T(bound(p.at("lo"))),T(bound(p.at("hi")))});
    T a = tc.draw(ints);
    T b = tc.draw(ints);
    T c = tc.draw(gs::integers<T>({std::min(a,b),std::max(a,b)}));
    return json::array({encode(a),encode(b),encode(c)});
}

template<class Case>
bool dependent_failure(Case& tc, const json& p, json& draws) {
    draws = json::array();
    if (needs_big(p)) draws = big_dependent(tc,p);
    else if (bound(p.at("hi")) > INT64_MAX) draws = dependent_draws<uint64_t>(tc,p);
    else draws = dependent_draws<int64_t>(tc,p);
    Big value = big_bound(draws.at(2));
    if (p.value("even_only",false)) tc.assume(value % 2 == 0);
    if (p.contains("multiple_of")) {
        Big divisor = big_bound(p.at("multiple_of"));
        if (divisor <= 0) throw std::invalid_argument("invalid divisor");
        tc.assume(value % divisor == 0);
    }
    return p.contains("fail_at") && value >= big_bound(p.at("fail_at")) &&
        (!p.contains("fail_through") || value <= big_bound(p.at("fail_through")));
}

json float_tag(double x) {
    uint64_t bits = std::bit_cast<uint64_t>(x);
    if (!std::isfinite(x) || bits == (uint64_t(1)<<63)) return json::array({"float",encode(bits)});
    return x;
}

json integer_node(const engine::IntegerChoice& node) {
    json bounds = {{"min_value",encode(node.lo)}, {"max_value",encode(node.hi)},
                   {"weights",nullptr}, {"shrink_towards",0}};
    return {{"type","integer"}, {"value",encode(node.value)},
            {"was_forced",false}, {"constraints",bounds}};
}

using ChildSpans = std::map<const engine::TestCase*,json>;
json nodes_of(const engine::TestCase& tc, const ChildSpans& spans = {}) {
    auto nodes = json::array();
    for (const auto& n : tc.choices()) {
        if (auto branch = std::get_if<engine::CloneChoice>(&n)) {
            auto child = branch->child.get();
            nodes.push_back({{"type","clone"},{"was_forced",false},{"value",nodes_of(*child,spans)},
                             {"constraints",{{"spans",spans.at(child)}}}});
        } else if (auto x = std::get_if<engine::IntegerChoice>(&n)) nodes.push_back(integer_node(*x));
        else if (auto x = std::get_if<engine::BigChoice>(&n)) {
            json bounds = {{"min_value",encode_big(x->lo)}, {"max_value",encode_big(x->hi)},
                           {"weights",nullptr}, {"shrink_towards",0}};
            nodes.push_back({{"type","integer"},{"value",encode_big(x->value)},
                             {"was_forced",false},{"constraints",bounds}});
        } else if (auto x = std::get_if<engine::FloatChoice>(&n)) {
            json bounds = {{"min_value",float_tag(x->lo)},{"max_value",float_tag(x->hi)},
                {"allow_nan",x->nan},{"allow_infinity",x->infinity},{"smallest_nonzero_magnitude",x->smallest}};
            nodes.push_back({{"type","float"},{"value",float_tag(x->value)},
                             {"was_forced",false},{"constraints",bounds}});
        } else if (auto x = std::get_if<engine::BinaryChoice>(&n)) {
            nodes.push_back({{"type","bytes"},{"value",json::array({"bytes",engine::detail::base64(x->value)})},
                {"constraints",{{"min_size",x->min_size},{"max_size",x->max_size}}},{"was_forced",false}});
        } else if (auto x = std::get_if<engine::StringChoice>(&n)) {
            nodes.push_back({{"type","string"},{"value",engine::detail::utf8(x->value)},
                {"constraints",{{"min_size",x->min_size},{"max_size",x->max_size},
                                {"intervals",x->intervals}}},{"was_forced",false}});
        } else {
            auto b = std::get<engine::BooleanChoice>(n);
            nodes.push_back({{"type","boolean"}, {"value",b.value}, {"was_forced",b.forced},
                             {"constraints",{{"p",b.p}}}});
        }
    }
    return nodes;
}

// Counts and elements are separate draws. An incomplete suffix retains its
// actual prefix even though draw_counted has not returned a vector.
json counted_values(const engine::TestCase& tc) {
    auto draws = json::array();
    for (auto& node : tc.choices()) draws.push_back(encode(std::get<engine::IntegerChoice>(node).value));
    return draws;
}

bool counted_supported(const json& p, bool replay = false) {
    if (!replay && p.at("kind")=="counted-sum") {
        auto hi = number(p.at("hi"));
        if (!p.contains("shrink") || !p.at("shrink").is_boolean() || !p.contains("fail_at") ||
            (p.at("shrink")==true ? bound(p.at("fail_at"))>1 : (hi<1 || hi>10)) ||
            (p.at("shrink")==true && bound(p.at("fail_at"))==1 &&
             (hi<1 || hi>10 || p.value("even_only",false) || p.value("multiple_of",1)!=1)) ||
            bound(p.at("fail_at"))<0 ||
            (p.contains("fail_through") && bound(p.at("fail_through"))<bound(p.at("fail_at"))))
            return false;
    }
    return p.at("lo")==0 && number(p.at("hi")) <= (replay ? std::numeric_limits<size_t>::max() : 65) &&
           (!p.contains("multiple_of") || number(p.at("multiple_of"))>0);
}

bool shrink_total(const json& p, uint64_t budget) {
    bool shrink = p.at("shrink").get<bool>();
    if (!budget || (!shrink && budget>24) || (shrink && budget==1 && number(p.at("hi"))>10))
        throw std::invalid_argument("unsupported totals budget");
    return shrink;
}

template<class Case> bool counted_failure(Case& tc, const json& p, json& draws) {
    auto xs = tc.draw_counted(number(p.at("hi")),p.value("sized",false));
    draws = json::array({xs.size()});
    for (auto x : xs) draws.push_back(x);
    Wide metric = xs.size();
    if (p.at("kind")=="counted-sum") {
        metric = 0;
        for (auto reading : xs) metric += reading;
    }
    if (p.contains("multiple_of")) tc.assume(metric%number(p.at("multiple_of"))==0);
    if (p.value("even_only",false)) tc.assume(metric%2==0);
    return p.contains("fail_at") && metric>=bound(p.at("fail_at")) &&
           (!p.contains("fail_through") || metric<=bound(p.at("fail_through")));
}

bool address_program(const json& kind) {
    return kind == "ipv4" || kind == "ipv6" || kind == "uuid";
}

// Both workers call their own frontend's generators. Keep generation and
// unshrunk failure replay on the same portable representation.
template<class Case> std::string draw_address(Case& tc, const json& p) {
    const auto& kind = p.at("kind");
    if (kind == "uuid") {
        // The portable program also supports Python's optional nil branch.
        if (p.at("allow_nil").get<bool>() && tc.draw(gs::weighted_booleans(0.1)))
            return std::string(32,'0');
        auto version = number(p.at("version"));
        auto value = tc.draw(version ? gs::uuids({int(version)}) : gs::uuids());
        std::erase(value,'-');
        return value;
    }
    if (kind == "ipv4" && p.contains("base")) {
        auto base = number(p.at("base"));
        auto last = base + (1ULL << (32-number(p.at("prefix"))))-1;
        return engine::detail::address_string(AF_INET,tc.draw(gs::integers<uint64_t>({base,last})));
    }
    auto gen = kind == "ipv4" ? gs::ip_addresses({4}) :
               p.at("mixed").get<bool>() ? gs::ip_addresses() : gs::ip_addresses({6});
    auto value = tc.draw(gen);
    if (value.find(':') == std::string::npos) return value;
    unsigned char bytes[16];
    if (inet_pton(AF_INET6,value.c_str(),bytes) != 1) throw std::runtime_error("invalid IPv6");
    value.clear();
    for (auto b : bytes) {
        value += "0123456789abcdef"[b >> 4];
        value += "0123456789abcdef"[b & 15];
    }
    return value;
}

bool streams_supported(const json& p) {
    if (!p.value("shrink",false)) return true;
    const auto& steps = p.at("steps");
    if (steps.size()==4 && steps[0]==json::array({"clone",0}) && steps[1]==steps[0]) {
        auto a = number(steps[2].at(1)), b = number(steps[3].at(1));
        return steps[2].at(0)=="int" && steps[3].at(0)=="int" &&
               ((a==1 && b==2) || (a==2 && b==1));
    }
    size_t depth = 0;
    while (depth<steps.size() && steps[depth]==json::array({"clone",depth})) ++depth;
    if (!depth || depth==steps.size() || steps.size()-depth>2) return false;
    for (size_t i=depth;i<steps.size();++i)
        if (steps[i].at(0)!="int" || number(steps[i].at(1))!=depth) return false;
    return true;
}

template<class Case>
engine::TestCase& native_state(Case& tc) {
    if constexpr (std::is_same_v<Case,engine::TestCase>) return tc;
    else return tc.state();
}

template<class Case, class F>
void with_frontend(Case& native, F& f) {
    if constexpr (std::is_same_v<Case,hegel::TestCase>) f(native);
    else { hegel::TestCase wrapper(native); f(wrapper); }
}

json stream_program(const json& p,uint64_t seed,uint64_t budget,
                    std::optional<std::string> replay = std::nullopt) {
    if (!replay && !streams_supported(p)) throw std::invalid_argument("unsupported stream shrink");
    using engine::detail::Status;
    struct Failure {};
    ChildSpans spans;
    json draws, trace = json::array(), result = {{"status","pass"}};
    auto property = [&](hegel::TestCase& root) {
        draws = json::array();
        spans.clear();
        if (!p.value("shrink",false)) root.disable_branch_shrinking();
        std::vector<engine::TestCase*> streams{&native_state(root)};
        Big sum = 0;
        for (const auto& step : p.at("steps")) {
            auto& state = *streams.at(number(step.at(1)));
            // The adaptation wraps the same native state in its public facade.
            auto apply = [&](hegel::TestCase& tc) {
                const auto& op = step.at(0);
                if (op=="clone") {
                    auto&& child = tc.branch();
                    streams.push_back(&native_state(child));
                    spans.emplace(streams.back(),json::array());
                    return;
                }
                bool integer = op=="int";
                if (!integer && op!="boolean") throw std::invalid_argument("unknown stream operation");
                if (&state!=streams.front()) {
                    // Direct draw and primitive labels from the pinned frontend.
                    // An interrupted draw still opens both zero-length spans.
                    auto start = state.choices().size();
                    auto end = start + !state.interrupted_draw();
                    auto& labels = spans.at(&state);
                    labels.push_back({integer ? "12151622342271564127" : "11831254163728645249",start,end,false});
                    labels.push_back({integer ? "4292566895643532246" : "14264759746430117512",start,end,false});
                }
                if (integer) {
                    auto lo = big_bound(step.size()==4 ? step.at(2) : p.at("lo"));
                    auto hi = big_bound(step.size()==4 ? step.at(3) : p.at("hi"));
                    Big x = tc.draw(gs::big_integers(lo,hi));
                    draws.push_back(encode_big(x));
                    sum += x;
                } else {
                    bool b = tc.draw(gs::booleans());
                    draws.push_back(b);
                    sum += int(b);
                }
            };
            with_frontend(state,apply);
        }
        if (p.contains("fail_at") && sum>=big_bound(p.at("fail_at")) &&
            (!p.contains("fail_through") || sum<=big_bound(p.at("fail_through")))) throw Failure{};
    };
    if (replay) {
        struct Replay { json event; std::string blob; };
        try {
            hegel::test([&](hegel::TestCase& tc) {
                bool failed = false;
                try { property(tc); } catch (const Failure&) { failed = true; }
                auto& state = native_state(tc);
                throw Replay{{{"phase","final"},{"verdict",failed ? "fail" : "pass"},{"draws",draws},
                              {"choice_nodes",nodes_of(state,spans)}},engine::detail::blob(state.consumed())};
            },{},{*replay});
        } catch (const Replay& r) { return {{"event",r.event},{"blob",r.blob}}; }
        catch (const engine::detail::Rejected&) { throw std::runtime_error("invalid clone replay"); }
        throw std::runtime_error("missing replay");
    }
    auto body = [&](engine::TestCase& state) { with_frontend(state,property); };
    auto observe = [&](const engine::TestCase& tc,std::string phase,Status status,bool accepted) {
        auto verdict = tc.incomplete() ? "interrupted" :
            status==Status::pass ? "pass" : status==Status::fail ? "fail" : "reject";
        trace.push_back({{"phase",phase},{"verdict",verdict},{"draws",draws},
                         {"choice_nodes",phase=="unreported" ? json(nullptr) : nodes_of(tc,spans)}});
        if (phase=="shrink") trace.back()["accepted"] = accepted;
        if (phase=="final") result = {{"status","fail"},{"draws",draws},{"blob",engine::detail::blob(tc.consumed())}};
    };
    try { engine::detail::run(body,{.test_cases=budget,.seed=seed},observe); }
    catch (const Failure&) { if (result.at("status")!="fail") throw std::runtime_error("missing final case"); }
    return {{"trace",trace},{"result",result}};
}
