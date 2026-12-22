#include <hegel/hegel.h>
#include "json.hpp"
#include <filesystem>
#include <fstream>
#include <iostream>

using json = nlohmann::json;
namespace gs = hegel::generators;
namespace fs = std::filesystem;

uint64_t number(const json& value) {
    if (value.is_number_unsigned()) return value.get<uint64_t>();
    if (value.is_array() && value.size() == 2 && value.at(0) == "integer") {
        auto s = value.at(1).get<std::string>();
        const auto n = std::stoull(s);
        if (n >= (1ULL << 63) && std::to_string(n) == s) return n;
    }
    throw std::invalid_argument("invalid unsigned integer");
}

using hegel::detail::Wide;
Wide bound(const json& x) {
    if (x.is_number_unsigned()) return x.get<uint64_t>();
    if (x.is_number_integer()) return x.get<int64_t>();
    if (x == json::array({"integer","-9223372036854775808"})) return INT64_MIN;
    return number(x);
}

json encode(Wide x) {
    if (x == INT64_MIN) return json::array({"integer","-9223372036854775808"});
    if (x > INT64_MAX) return json::array({"integer",std::to_string(uint64_t(x))});
    return int64_t(x);
}

bool supported(const json& p) {
    auto& k = p.at("kind");
    if (k == "boolean") return p.size() == 1;
    if (k == "weighted") return p.size() == 2 && p.contains("p");
    if (k != "integer") return false;
    static const std::set<std::string> keys{"kind","lo","hi","fail_at","fail_through","multiple_of",
                                            "even_only","suppress_filter"};
    for (const auto& item : p.items()) if (!keys.contains(item.key())) return false;
    if (p.contains("multiple_of") && !bound(p.at("multiple_of"))) return false;
    try {
        Wide lo = bound(p.at("lo")), hi = bound(p.at("hi"));
        return lo >= 0 || hi <= INT64_MAX;
    } catch (const std::exception&) { return false; }
}

json integer_run(const json& p, uint64_t seed, uint64_t budget) {
    using hegel::detail::Status;
    struct Failure { Wide x; };
    Wide lo = bound(p.at("lo")), hi = bound(p.at("hi"));
    auto trace = json::array();
    auto body = [&](hegel::TestCase& tc) {
        Wide x;
        if (hi > INT64_MAX)
            x = tc.draw(gs::integers<uint64_t>({uint64_t(lo), uint64_t(hi)}));
        else
            x = tc.draw(gs::integers<int64_t>({int64_t(lo), int64_t(hi)}));
        if (p.value("even_only",false)) tc.assume(x%2 == 0);
        if (p.contains("multiple_of")) tc.assume(x%bound(p.at("multiple_of")) == 0);
        if (p.contains("fail_at") && x >= bound(p.at("fail_at")) &&
            (!p.contains("fail_through") || x <= bound(p.at("fail_through"))))
            throw Failure{x};
    };
    auto observe = [&](const hegel::TestCase& tc, std::string phase, Status status, bool accepted) {
        auto node = std::get<hegel::IntegerChoice>(tc.choices().at(0));
        json bounds = {{"min_value",encode(node.lo)}, {"max_value",encode(node.hi)},
                       {"weights",nullptr}, {"shrink_towards",0}};
        json choice = {{"type","integer"}, {"value",encode(node.value)},
                       {"was_forced",false}, {"constraints",bounds}};
        auto verdict = status == Status::pass ? "pass" : status == Status::fail ? "fail" : "reject";
        trace.push_back({{"draws",json::array({encode(node.value)})}, {"verdict",verdict},
                         {"phase",phase}, {"choice_nodes",json::array({choice})}});
        if (phase == "unreported") trace.back()["choice_nodes"] = nullptr;
        if (phase == "shrink") trace.back()["accepted"] = accepted;
    };
    json result = {{"status","pass"}};
    hegel::Settings settings{.test_cases = budget, .seed = seed};
    if (p.value("suppress_filter",false)) settings.suppress_health_check = {hegel::HealthCheck::FilterTooMuch};
    try {
        hegel::detail::run(body,settings,observe);
    } catch (const Failure& failure) {
        result = {{"status","fail"}, {"draws",json::array({encode(failure.x)})},
                  {"blob",hegel::detail::integer_blob(failure.x)}};
    } catch (const hegel::FailedHealthCheck&) {
        result = {{"status","health_check"}, {"check","filter_too_much"}};
    } catch (const hegel::Unsatisfiable&) {
        result = {{"status","unsatisfiable"}};
    }
    return {{"trace",trace}, {"result",result}};
}

json run(const json& program, uint64_t seed, uint64_t budget) {
    const auto& kind = program.at("kind");
    if (!supported(program)) throw std::invalid_argument("unsupported program");
    if (kind == "integer") return integer_run(program, seed, budget);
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
    struct Failure { Wide x; };
    try {
        hegel::test([&](hegel::TestCase& tc) {
            Wide lo = bound(p.at("lo")), hi = bound(p.at("hi"));
            Wide x;
            if (hi > INT64_MAX)
                x = tc.draw(gs::integers<uint64_t>({uint64_t(lo),uint64_t(hi)}));
            else
                x = tc.draw(gs::integers<int64_t>({int64_t(lo),int64_t(hi)}));
            if (p.value("even_only",false) && x%2) return;
            if (p.contains("multiple_of") && x%bound(p.at("multiple_of"))) return;
            if (x >= bound(p.at("fail_at")) &&
                (!p.contains("fail_through") || x <= bound(p.at("fail_through"))))
                throw Failure{x};
        }, {}, {result.at("blob").get<std::string>()});
    } catch (const Failure& failure) {
        if (json::array({encode(failure.x)}) == result.at("draws")) return;
    }
    throw std::runtime_error("wrong failure replay");
}

void verify(const fs::path& root) {
    size_t runs = 0, calls = 0, skipped = 0, replays = 0;
    for (auto& entry : fs::recursive_directory_iterator(root)) {
        if (entry.path().extension() != ".json") continue;
        auto corpus = json::parse(std::ifstream(entry.path()));
        for (auto& item : corpus.at("runs")) {
            auto& p = item.at("program");
            if (p.at("kind") == "integer" && item.at("result").at("status") == "fail") {
                replay_integer(p,item.at("result"));
                ++replays;
            }
            if (!supported(p)) {
                ++skipped;
                continue;
            }
            auto actual = run(p, number(item.at("seed")),
                              item.value("budget", number(corpus.at("settings").at("test_cases"))));
            if (actual.at("trace") != item.at("trace") || actual.at("result") != item.at("result"))
                throw std::runtime_error(entry.path().string() + " mismatch " + p.dump());
            ++runs;
            calls += actual.at("trace").size();
        }
    }
    if (!runs) throw std::runtime_error("no matching fixtures");
    std::cout << runs << " runs, " << calls << " calls, " << skipped << " traces skipped, "
              << replays << " integer failure replays\n";
}

int main(int argc, char** argv) {
    if (argc == 2) {
        verify(argv[1]);
        return 0;
    }
    for (std::string line; std::getline(std::cin,line);) {
        try {
            auto req = json::parse(line);
            auto result = run(req.at("program"), number(req.at("seed")), number(req.at("budget")));
            std::cout << result.dump() << std::endl;
        } catch (const std::exception& error) {
            std::cout << json{{"error",error.what()}}.dump() << std::endl;
        }
    }
}
