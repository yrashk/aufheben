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

json run(const json& program, uint64_t seed, uint64_t budget) {
    const auto& kind = program.at("kind");
    if (kind != "boolean" && kind != "weighted") throw std::invalid_argument("unsupported kind");
    if (program.size() != (kind == "boolean" ? 1 : 2))
        throw std::invalid_argument("unsupported program options");
    const auto gen = kind == "boolean" ? gs::booleans() :
                     gs::weighted_booleans(program.at("p").get<double>());
    auto trace = json::array();
    hegel::test([&](hegel::TestCase& tc) {
        bool value = tc.draw(gen);
        auto node = tc.choices().at(0);
        json choice = {{"type","boolean"}, {"value",node.value}, {"was_forced",node.forced},
                       {"constraints",{{"p",node.p}}}};
        trace.push_back({{"draws",json::array({value})}, {"verdict","pass"},
                         {"phase","generate"}, {"choice_nodes",json::array({choice})}});
    }, {.test_cases = budget, .seed = seed});
    return {{"trace",trace}, {"result",{{"status","pass"}}}};
}

void verify(const fs::path& root) {
    size_t runs = 0, calls = 0, skipped = 0;
    for (auto& entry : fs::recursive_directory_iterator(root)) {
        if (entry.path().extension() != ".json") continue;
        auto corpus = json::parse(std::ifstream(entry.path()));
        for (auto& item : corpus.at("runs")) {
            auto& p = item.at("program");
            if (p.at("kind") != "boolean" && p.at("kind") != "weighted") {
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
    std::cout << runs << " runs, " << calls << " calls, " << skipped << " skipped\n";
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
