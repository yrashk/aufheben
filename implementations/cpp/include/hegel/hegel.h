#pragma once
// Public API subset based on hegeldev/hegel's C++ frontend (LICENSE.hegel).
#include <array>
#include <bit>
#include <cmath>
#include <cstdint>
#include <numbers>
#include <optional>
#include <random>
#include <stdexcept>
#include <string>
#include <vector>

namespace hegel {
using std::uint64_t;
struct Settings {
    uint64_t test_cases = 100;
    std::optional<uint64_t> seed = std::nullopt;
};

namespace detail {
class Stream {
    std::array<uint64_t, 4> state;
    explicit Stream(std::array<uint64_t, 4> words) : state(words) {}

    double unit() { return (word() >> 11) * 0x1p-53; }

    double gamma(double shape) {
        if (shape < 1) {
            const double g = gamma(shape + 1);
            return g * std::pow(unit(), 1 / shape);
        }
        const double d = shape - 1.0 / 3, c = 1 / std::sqrt(9 * d);
        for (;;) {
            const double radius = std::sqrt(-2 * std::log(1 - unit()));
            const double x = radius * std::cos(2 * std::numbers::pi * unit());
            const double t = 1 + c * x;
            if (t <= 0) continue;
            const double v = t*t*t, u = unit();
            if (u < 1 - 0.0331*x*x*x*x ||
                std::log(u) < 0.5*x*x + d*(1-v+std::log(v))) return d*v;
        }
    }

public:
    explicit Stream(uint64_t seed) {
        for (auto& value : state) {
            auto z = (seed += 0x9e3779b97f4a7c15ULL);
            z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ULL;
            z = (z ^ (z >> 27)) * 0x94d049bb133111ebULL;
            value = z ^ (z >> 31);
        }
    }

    uint64_t word() {
        auto& [a,b,c,d] = state;
        const auto result = a + std::rotl(a + d, 23);
        const auto t = b << 17;
        c ^= a;
        d ^= b;
        b ^= c;
        a ^= d;
        c ^= t;
        d = std::rotl(d, 45);
        return result;
    }

    Stream spawn() {
        Stream child({word(), word(), word(), word()});
        // Every fresh case consumes both distributions, even for a Boolean.
        for (double shape : {0.08, 0.8, 0.12, 2.2}) child.gamma(shape);
        for (int i = 0; i < 16; ++i) child.gamma(i >= 9 && i < 14 ? 0.125 : 0.25);
        child.gamma(4);
        return child;
    }
};

inline std::vector<bool> decode(const std::string& blob) {
    const std::string alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    std::vector<unsigned char> raw;
    unsigned acc = 0, bits = 0;
    size_t end = blob.find('=');
    if (end == std::string::npos) end = blob.size();
    if (blob.size() % 4 || blob.size() - end > 2 ||
        blob.find_first_not_of('=', end) != std::string::npos)
        throw std::invalid_argument("invalid padding");
    for (size_t i = 0; i < end; ++i) {
        auto n = alphabet.find(blob[i]);
        if (n == std::string::npos) throw std::invalid_argument("invalid base64");
        acc = (acc << 6) | unsigned(n);
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            raw.push_back(static_cast<unsigned char>(acc >> bits));
        }
    }
    if ((acc & ((1u << bits)-1)) || raw.size() < 5 || raw[0] != 0)
        throw std::invalid_argument("expected raw choice tape");
    uint64_t count = 0;
    for (int i = 0; i < 4; ++i) count |= uint64_t(raw[i+1]) << (8*i);
    if (5 + 2*count != raw.size()) throw std::invalid_argument("wrong tape length");
    std::vector<bool> values;
    for (size_t i = 5; i < raw.size(); i += 2) {
        if (raw[i] != 1 || raw[i+1] > 1) throw std::invalid_argument("expected Boolean");
        values.push_back(raw[i+1] == 1);
    }
    return values;
}
} // namespace detail

template<class T> class Generator;
template<> class Generator<bool> {
public:
    const double p;
    explicit Generator(double probability) : p(probability) {
        if (!(0 <= p && p <= 1)) throw std::invalid_argument("invalid probability");
    }
};
namespace generators {
inline Generator<bool> weighted_booleans(double p) { return Generator<bool>(p); }
inline Generator<bool> booleans() { return weighted_booleans(0.5); }
}

struct BooleanChoice { double p; bool value, forced; };
class TestCase {
    std::optional<detail::Stream> stream;
    const std::vector<bool>* tape;
    std::vector<BooleanChoice> nodes;
public:
    explicit TestCase(std::optional<detail::Stream> rng, const std::vector<bool>* replay = nullptr)
        : stream(rng), tape(replay) {}
    const auto& choices() const { return nodes; }
    bool draw(Generator<bool> generator) {
        const double p = generator.p;
        const bool forced = p == 0 || p == 1;
        bool value = p == 1;
        if (tape) {
            if (nodes.size() >= tape->size()) throw std::invalid_argument("short tape");
            const bool next = (*tape)[nodes.size()];
            if (forced && next != value) throw std::invalid_argument("incompatible choice");
            value = next;
        } else if (!forced && stream) {
            value = stream->word() < static_cast<uint64_t>(p * 0x1p64);
        }
        nodes.push_back({p, value, forced});
        return value;
    }
};

template<class Body>
void test(Body body, Settings settings = {}, const std::vector<std::string>& blobs = {}) {
    if (!blobs.empty()) {
        if (blobs.size() != 1) throw std::invalid_argument("expected one failure");
        auto tape = detail::decode(blobs.front());
        TestCase tc(std::nullopt, &tape);
        try {
            body(tc);
        } catch (...) {
            if (tc.choices().size() != tape.size()) throw std::invalid_argument("unused choices");
            throw;
        }
        throw std::runtime_error("failure did not reproduce");
    }
    if (!settings.test_cases) throw std::invalid_argument("zero budget");
    detail::Stream root(settings.seed ? *settings.seed : std::random_device{}());
    for (uint64_t i = 0; i < settings.test_cases; ++i) {
        std::optional<detail::Stream> rng;
        if (i || settings.test_cases == 1) rng = root.spawn();
        TestCase tc(rng);
        body(tc);
        if (tc.choices().empty()) break;
    }
}
} // namespace hegel
