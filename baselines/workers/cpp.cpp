#include <hegel/hegel.h>
#include "json.hpp"
#include <iostream>
#include <numeric>

using json = nlohmann::json;
namespace gs = hegel::generators;
struct Counterexample : std::exception {};

json check(const json& request) {
    const auto& p = request.at("program");
    hegel::Settings settings;
    settings.seed = request.at("seed").get<uint64_t>();
    settings.test_cases = request.at("budget").get<uint64_t>();
    settings.database = hegel::Database::disabled();
    settings.derandomize = false;
    settings.report_multiple_failures = false;
    settings.stop_on_first_failure = true;
    settings.print_blob = false;
    settings.verbosity = hegel::Verbosity::Quiet;
    settings.phases = {hegel::Phase::Generate, hegel::Phase::Shrink};
    if (p.value("suppress_filter", false))
        settings.suppress_health_check = {hegel::HealthCheck::FilterTooMuch};
    std::vector<std::string> blobs;
    if (request.contains("blob")) blobs.push_back(request.at("blob").get<std::string>());
    auto trace = json::array();
    std::string status = "pass";
    auto body = [&](hegel::TestCase& tc) {
        trace.push_back({{"draws", json::array()}, {"verdict", "interrupted"}});
        auto& event = trace.back();
        auto& draws = event["draws"];
        const auto& kind = p.at("kind");
        if (kind == "boolean" || kind == "weighted") {
            draws.push_back(tc.draw(kind == "boolean" ? gs::booleans()
                : gs::weighted_booleans(p.at("p").get<double>())));
            event["verdict"] = "pass";
            return;
        }
        if (kind == "integer" && p.at("hi").is_number_unsigned() &&
            p.at("hi").get<uint64_t>() > INT64_MAX) {
            draws.push_back(tc.draw(gs::integers<uint64_t>({.min_value = p.at("lo").get<uint64_t>(),
                                                           .max_value = p.at("hi").get<uint64_t>()})));
            event["verdict"] = "pass";
            return;
        }
        auto ints = gs::integers<int64_t>({.min_value = p.at("lo").get<int64_t>(),
                                           .max_value = p.at("hi").get<int64_t>()});
        int64_t x;
        if (kind == "integer") {
            x = tc.draw(ints);
            draws.push_back(x);
        } else if (kind == "affine") {
            x = tc.draw(ints.map([&](int64_t v) {
                return v * p.at("scale").get<int64_t>() + p.at("offset").get<int64_t>();
            }));
            draws.push_back(x);
        } else if (kind == "dependent") {
            x = tc.draw(ints);
            auto y = tc.draw(ints);
            auto z = tc.draw(gs::integers<int64_t>({.min_value = std::min(x, y),
                                                    .max_value = std::max(x, y)}));
            draws = {x, y, z};
        } else if (kind == "list") {
            auto list = tc.draw(gs::vectors(ints, {.min_size = p.at("minimum").get<size_t>(),
                                                    .max_size = p.at("maximum").get<size_t>()}));
            draws.push_back(list);
            x = std::accumulate(list.begin(), list.end(), int64_t{0});
        } else {
            throw std::invalid_argument("unsupported program");
        }
        if ((p.value("even_only", false) && x % 2) ||
            (p.contains("multiple_of") && x % p.at("multiple_of").get<int64_t>())) {
            event["verdict"] = "reject";
            tc.assume(false);
        }
        if (p.contains("fail_at") && x >= p.at("fail_at").get<int64_t>() &&
            x <= p.value("fail_through", x)) {
            event["verdict"] = "fail";
            throw Counterexample();
        }
        event["verdict"] = "pass";
    };
    try {
        hegel::test(body, settings, blobs);
    } catch (const Counterexample&) {
        status = "fail";
    } catch (const hegel::FailedHealthCheck& e) {
        if (e.health_check() != hegel::HealthCheck::FilterTooMuch) throw;
        status = "health_check";
    } catch (const hegel::Unsatisfiable&) {
        status = "unsatisfiable";
    }
    return {{"trace", trace}, {"status", status}};
}

int main() {
    std::cout << json{{"compiler", __VERSION__}, {"core", hegel::engine_version()}} << std::endl;
    std::string line;
    while (std::getline(std::cin, line)) {
        try {
            std::cout << check(json::parse(line)) << std::endl;
        } catch (const std::exception& e) {
            std::cout << json{{"error", e.what()}} << std::endl;
        }
    }
}
