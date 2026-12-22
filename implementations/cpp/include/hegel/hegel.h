#pragma once
// Public API subset based on hegeldev/hegel's C++ frontend (LICENSE.hegel).
#include "integers.h"
#include "vector_shrink.h"
#include <exception>
#include <functional>
#include <utility>
#include <variant>
#include <zlib.h>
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
enum class HealthCheck { FilterTooMuch };
struct Settings {
    uint64_t test_cases = 100;
    std::optional<uint64_t> seed = std::nullopt;
    std::vector<HealthCheck> suppress_health_check = {};
};

namespace detail {
struct Rejected {};
inline double continuation(size_t low, size_t high) {
    return low == high ? 0.99 : 1-1/(2+std::min(double(std::max(low,size_t(5))),double(high-low)/2));
}
class Stream {
    std::array<uint64_t, 4> state;
    std::array<double,4> weights{};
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

    size_t index(uint64_t n) {
        uint64_t product = n*(word() >> 32);
        uint64_t low = uint32_t(product), high = product >> 32;
        if (low > (1ULL << 32) - n)
            high += (low + ((n*(word() >> 32)) >> 32)) >> 32;
        return high;
    }

    // Multiply a two-word random fraction by a narrow interval size.
    uint64_t uniform(uint64_t n) {
        auto product = [&]() {
            UWide a = UWide(word())*n;
            UWide b = UWide(word())*n + (a >> 64);
            return std::pair{uint64_t(b >> 64), (b << 64) | uint64_t(a)};
        };
        auto [high, low] = product();
        if (low > -UWide(n) && low + product().first < low) ++high;
        return high;
    }

    Wide integer(Wide lo, Wide hi) {
        if (lo == hi) return lo;
        static const Pools pools;
        const auto u = unit();
        auto range = [&](const auto& pool) {
            return std::pair{std::lower_bound(pool.begin(), pool.end(), lo),
                             std::upper_bound(pool.begin(), pool.end(), hi)};
        };
        if (hi-lo < 256) {
            std::set<Wide> pool{lo, hi};
            for (const auto* values : {&pools.special, &pools.diffuse}) {
                auto [first,last] = range(*values);
                pool.insert(first,last);
            }
            if (u < std::min(0.5, 0.01*pool.size()))
                return *std::next(pool.begin(),index(pool.size()));
        } else {
            double cut = weights[0];
            if (u < cut) return std::array<Wide,4>{lo, hi, lo+1, hi-1}[index(4)];
            int i = 1;
            for (const auto* values : {&pools.special, &pools.diffuse}) {
                cut += weights[i++];
                if (u < cut) {
                    auto [first,last] = range(*values);
                    if (first != last) return first[index(last-first)];
                }
            }
        }
        double a = cdf(double(lo)-0.5), b = cdf(double(hi)+0.5);
        if (b-a < 1e-13) return lo + uniform(uint64_t(hi-lo+1));
        double x = inverse(a+unit()*(b-a));
        return std::clamp(Wide(std::round(x)), lo, hi);
    }

    bool coin(double p) {
        return (word() & 255) >= std::clamp(uint64_t(256*(1-p)),uint64_t(1),uint64_t(255));
    }

    Stream spawn() {
        Stream child({word(), word(), word(), word()});
        // Every fresh case consumes both distributions, even for a Boolean.
        double total = 0;
        int i = 0;
        for (double shape : {0.08, 0.8, 0.12, 2.2}) {
            child.weights[i] = child.gamma(shape);
            total += child.weights[i++];
        }
        for (auto& weight : child.weights) weight /= total;
        for (int i = 0; i < 16; ++i) child.gamma(i >= 9 && i < 14 ? 0.125 : 0.25);
        child.gamma(4);
        return child;
    }
};


inline Tape decode(const std::string& blob) {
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
    if ((acc & ((1u << bits)-1)) || raw.empty() || raw[0] > 1)
        throw std::invalid_argument("invalid choice tape");
    constexpr size_t limit = 16 << 20;
    if (raw.size() > limit+1) throw std::invalid_argument("oversize tape");
    if (raw[0] == 1) {
        uLong source = raw.size()-1;
        for (uLongf capacity = 256; ; capacity *= 2) {
            if (capacity > limit) throw std::invalid_argument("oversize decoded tape");
            std::vector<unsigned char> bytes(capacity+1);
            uLongf length = capacity;
            source = raw.size()-1;
            int rc = uncompress2(bytes.data()+1, &length, raw.data()+1, &source);
            if (rc == Z_BUF_ERROR) continue;
            if (rc != Z_OK || source != raw.size()-1) throw std::invalid_argument("invalid zlib tape");
            bytes.resize(length+1);
            raw.swap(bytes);
            break;
        }
    }
    size_t pos = 1;
    auto length = [&]() {
        if (raw.size()-pos < 4) throw std::invalid_argument("short length");
        uint64_t n = 0;
        for (int i = 0; i < 4; ++i) n |= uint64_t(raw[pos++]) << (8*i);
        return n;
    };
    const auto count = length();
    Tape values;
    for (uint64_t i = 0; i < count; ++i) {
        if (raw.size()-pos < 2) throw std::invalid_argument("truncated choice");
        int type = raw[pos++], tag = raw[pos++];
        if (type == 1 && tag <= 1) {
            values.emplace_back(tag == 1);
        } else if (type == 0 && tag == 10) {
            auto n = length();
            if (!n || n > 9 || n > raw.size()-pos) throw std::invalid_argument("invalid integer");
            Wide x = 0;
            for (size_t j = 0; j < n; ++j) x |= Wide(raw[pos++]) << (8*j);
            if (raw[pos-1] & 128) x -= Wide(1) << (8*n);
            values.emplace_back(x);
        } else throw std::invalid_argument("unsupported choice");
    }
    if (pos != raw.size()) throw std::invalid_argument("trailing bytes");
    return values;
}
} // namespace detail

template<class Source, class Transform> struct Mapped {
    Source source;
    Transform transform;
    template<class F> auto map(F f) const {
        return Mapped<Mapped,F>{*this,std::move(f)};
    }
};

template<class T> class Generator {
    static_assert(std::is_integral_v<T> && sizeof(T) <= 8);
public:
    const T lo, hi;
    template<class F> auto map(F f) const {
        return Mapped<Generator,F>{*this,std::move(f)};
    }
};
template<> class Generator<bool> {
public:
    const double p;
    template<class F> auto map(F f) const {
        return Mapped<Generator,F>{*this,std::move(f)};
    }
    explicit Generator(double probability) : p(probability) {
        if (!(0 <= p && p <= 1)) throw std::invalid_argument("invalid probability");
    }
};
class TestCase;
template<> class Generator<std::string> {
public:
    std::function<std::string(TestCase&)> generate;
    template<class F> auto map(F f) const {
        return Mapped<Generator,F>{*this,std::move(f)};
    }
};
namespace generators {
struct UuidsParams { std::optional<int> version = {}; };
inline Generator<std::string> uuids(UuidsParams params = {});
struct VectorsParams {
    size_t min_size = 0;
    std::optional<size_t> max_size = std::nullopt;
    bool unique = false;
};
template<class G> struct Vectors {
    G elements;
    VectorsParams params;
    template<class F> auto map(F f) const {
        return Mapped<Vectors,F>{*this,std::move(f)};
    }
};
template<class G> auto vectors(G elements, VectorsParams params = {}) {
    if (params.max_size && params.min_size > *params.max_size)
        throw std::invalid_argument("empty size range");
    return Vectors<G>{std::move(elements),params};
}

struct SetsParams {
    size_t min_size = 0;
    std::optional<size_t> max_size = std::nullopt;
};
template<class G> auto sets(G elements, SetsParams params = {}) {
    return vectors(std::move(elements),{params.min_size,params.max_size,true})
        .map([](auto xs) {
            using T = typename decltype(xs)::value_type;
            return std::set<T>(xs.begin(),xs.end());
        });
}
template<class T> struct IntegersParams {
    std::optional<T> min_value = {}, max_value = {};
};
template<class T = int64_t>
Generator<T> integers(IntegersParams<T> params = {}) {
    T lo = params.min_value.value_or(std::numeric_limits<T>::lowest());
    T hi = params.max_value.value_or(std::numeric_limits<T>::max());
    if (lo > hi) throw std::invalid_argument("empty integer range");
    return {lo, hi};
}
inline Generator<bool> weighted_booleans(double p) { return Generator<bool>(p); }
inline Generator<bool> booleans() { return weighted_booleans(0.5); }
}

struct BooleanChoice { double p; bool value, forced, collection = false; };
struct IntegerChoice { detail::Wide lo, hi, value; bool standalone = true; };
using Choice = std::variant<BooleanChoice,IntegerChoice>;
class TestCase {
    std::optional<detail::Stream> stream;
    const detail::Tape* tape;
    bool partial;
    size_t vector_limit = 0;
    size_t vector_choices = 0;
    void check_remaining() const {
        if (nodes.size() < tape->size()) return;
        if (partial) throw detail::Rejected{};
        throw std::invalid_argument("short tape");
    }
    const std::vector<Choice>* source;
    bool was_simplest() const {
        const auto& original = source->at(nodes.size());
        const auto& previous = tape->at(nodes.size());
        if (auto n = std::get_if<IntegerChoice>(&original))
            return std::get<detail::Wide>(previous) == std::clamp(detail::Wide(0),n->lo,n->hi);
        return !std::get<bool>(previous);
    }
    std::vector<Choice> nodes;
public:
    explicit TestCase(std::optional<detail::Stream> rng, const detail::Tape* replay = nullptr,
                      const std::vector<Choice>* proposal_source = nullptr, bool incomplete = false)
        : stream(rng), tape(replay), partial(incomplete), source(proposal_source) {}
    size_t vector_maximum() const { return vector_choices == nodes.size() ? vector_limit : 0; }
    void assume(bool condition) const { if (!condition) throw detail::Rejected{}; }
    const auto& choices() const { return nodes; }
    template<class Source, class Transform>
    auto draw(const Mapped<Source,Transform>& generator) {
        return std::invoke(generator.transform, draw(generator.source));
    }

    std::string draw(const Generator<std::string>& generator) { return generator.generate(*this); }
    template<class T> T draw(Generator<T> generator) { return integer(generator,true); }

private:
    friend Generator<std::string> generators::uuids(generators::UuidsParams);
    template<class T> T integer(Generator<T> generator, bool standalone) {
        T value;
        if (tape && (!source || nodes.size() < tape->size())) {
            check_remaining();
            auto x = std::get_if<detail::Wide>(&(*tape)[nodes.size()]);
            if (x && *x >= generator.lo && *x <= generator.hi) value = T(*x);
            else if (source) {
                value = std::clamp(T(0),generator.lo,generator.hi);
                if (!was_simplest()) {
                    if (value < generator.hi) ++value;
                    else if (value > generator.lo) --value;
                }
            } else throw std::invalid_argument("incompatible integer");
        } else {
            value = stream ? T(stream->integer(generator.lo, generator.hi)) :
                             std::clamp(T(0), generator.lo, generator.hi);
        }
        nodes.push_back(IntegerChoice{generator.lo, generator.hi, value, standalone});
        return value;
    }
public:
    bool draw(Generator<bool> generator) {
        auto p = generator.p;
        std::optional<bool> forced;
        if (p == 0 || p == 1) forced = p == 1;
        return boolean(p,forced,false);
    }

    template<class G>
    auto draw(const generators::Vectors<G>& generator) {
        using T = decltype(draw(generator.elements));
        const bool first = nodes.empty();
        std::vector<T> values;
        const auto& params = generator.params;
        const size_t low = params.min_size;
        const size_t high = params.max_size.value_or(std::numeric_limits<size_t>::max());
        const double p = detail::continuation(low,high);
        size_t rejected = 0;
        for (;;) {
            bool stop = rejected > std::max(size_t(3),2*values.size());
            if (stop && values.size() < low) throw detail::Rejected{};
            if (low == high) {
                if (values.size() == high) break;
            } else {
                std::optional<bool> forced;
                if (values.size() == high || stop) forced = false;
                else if (values.size() < low) forced = true;
                if (!boolean(p,forced,true)) break;
            }
            auto x = draw(generator.elements);
            if (params.unique) {
                if constexpr (requires { x == x; }) {
                    if (std::find(values.begin(),values.end(),x) != values.end()) {
                        ++rejected;
                        continue;
                    }
                } else throw std::invalid_argument("unique vectors require equality");
            }
            values.push_back(std::move(x));
        }
        if (first && !params.unique && low == 0 && high > 0 && nodes.size() == 2*values.size()+1) {
            vector_limit = high;
            vector_choices = nodes.size();
        }
        return values;
    }

private:
    bool boolean(double p, std::optional<bool> forced, bool collection) {
        bool value = forced.value_or(false);
        if (tape && (!source || nodes.size() < tape->size())) {
            check_remaining();
            auto next = std::get_if<bool>(&(*tape)[nodes.size()]);
            if (next && (!forced || *next == value)) value = *next;
            else if (!source) throw std::invalid_argument("incompatible Boolean");
            else if (!forced) value = !was_simplest();
        } else if (!forced && stream) {
            value = collection ? stream->coin(p) : stream->word() < static_cast<uint64_t>(p * 0x1p64);
        }
        nodes.push_back(BooleanChoice{p,value,forced.has_value(),collection});
        return value;
    }
};

inline Generator<std::string> generators::uuids(UuidsParams params) {
    if (params.version && (*params.version < 1 || *params.version > 5))
        throw std::invalid_argument("uuids version must be between 1 and 5");
    return {[version = params.version](TestCase& tc) {
        // The two internal choices are observable, but neither is a separate
        // generator span eligible for independent mutation.
        const auto word = integers<uint64_t>();
        uint64_t high = tc.integer(word,false);
        uint64_t low = tc.integer(word,false);
        if (version) {
            high = (high & ~uint64_t(0xf000)) | (uint64_t(*version) << 12);
            low = (low & (UINT64_MAX >> 2)) | (uint64_t(1) << 63);
        } else if (high == 0 && low == 0) {
            low = 1;
        }
        std::string result;
        result.reserve(36);
        for (int i = 0; i < 32; ++i) {
            if (i == 8 || i == 12 || i == 16 || i == 20) result += '-';
            const auto bits = i < 16 ? high : low;
            result += "0123456789abcdef"[(bits >> (4*(15-i%16))) & 15];
        }
        return result;
    }};
}

struct FailedHealthCheck : std::runtime_error { using runtime_error::runtime_error; };
struct Unsatisfiable : std::runtime_error { using runtime_error::runtime_error; };

namespace detail {
// A proposal is consumed before the next one is sampled. Generating the
// whole batch up front would advance the parent stream in the wrong order.
class Proposals {
    std::vector<Choice> source;
    std::vector<std::vector<size_t>> groups;
    Tape original_values;
    std::set<Tape> seen;
    unsigned remaining = 0;
public:
    const auto& original() const { return source; }
    void record(const TestCase& tc, bool fresh_success) {
        if (tc.choices().empty()) return;
        Tape values;
        std::vector<size_t> ints, flags;
        for (auto& node : tc.choices()) {
            if (auto integer = std::get_if<IntegerChoice>(&node)) {
                if (integer->standalone) ints.push_back(values.size());
                values.emplace_back(integer->value);
            } else {
                auto flag = std::get<BooleanChoice>(node);
                if (!flag.collection) flags.push_back(values.size());
                values.emplace_back(flag.value);
            }
        }
        if (!ints.empty() || !flags.empty()) seen.insert(values);
        if (!fresh_success) return;
        groups.clear();
        if (ints.size() >= 2) groups.push_back(std::move(ints));
        if (flags.size() >= 2) groups.push_back(std::move(flags));
        if (!groups.empty()) {
            source = tc.choices();
            original_values = std::move(values);
            remaining = 5;
        }
    }

    std::optional<Tape> next(Stream& stream) {
        while (remaining) {
            --remaining;
            auto& group = groups[stream.index(groups.size())];
            auto i = stream.index(group.size());
            auto j = stream.index(group.size()-1);
            if (j >= i) ++j;
            if (i > j) std::swap(i,j);
            i = group[i];
            j = group[j];
            if (auto a = std::get_if<IntegerChoice>(&source[i])) {
                auto b = std::get<IntegerChoice>(source[j]);
                if (a->lo != b.lo || a->hi != b.hi) continue;
            } else if (std::get<BooleanChoice>(source[i]).p != std::get<BooleanChoice>(source[j]).p)
                continue;
            auto values = original_values;
            if (stream.word() >> 63) values[j] = values[i];
            else values[i] = values[j];
            if (!seen.contains(values)) return values;
        }
        return std::nullopt;
    }
};
enum class Status { pass, reject, fail };
template<class Body, class Observer>
void run(Body& body, Settings settings, Observer observe) {
    if (!settings.test_cases) throw std::invalid_argument("zero budget");
    Stream root(settings.seed ? *settings.seed : std::random_device{}());
    std::exception_ptr failure;
    auto evaluate = [&](TestCase& tc, const char* phase, bool eligible = false) {
        Status status = Status::pass;
        try { body(tc); }
        catch (const Rejected&) { status = Status::reject; }
        catch (...) {
            failure = std::current_exception();
            status = Status::fail;
        }
        observe(tc,phase,status,eligible && status == Status::fail);
        return status;
    };
    uint64_t valid = 0, invalid = 0;
    Proposals proposals;
    while (valid < settings.test_cases) {
        auto prefix = proposals.next(root);
        std::optional<Stream> rng;
        if (valid || invalid || settings.test_cases == 1) rng = root.spawn();
        TestCase tc(rng,prefix ? &*prefix : nullptr,prefix ? &proposals.original() : nullptr);
        auto status = evaluate(tc,"generate");
        if (status == Status::fail) {
            if (tc.vector_maximum() && tc.choices().size() >= 3) {
                Values initial;
                Wide high = 0;
                for (size_t i = 1; i < tc.choices().size(); i += 2) {
                    auto node = std::get_if<IntegerChoice>(&tc.choices()[i]);
                    if (!node || node->lo != 0 || (i > 1 && high != node->hi))
                        std::rethrow_exception(failure);
                    high = node->hi;
                    initial.push_back(node->value);
                }
                auto retry = [&](const Tape& tape, const char* phase, bool eligible, bool partial) {
                    TestCase candidate(std::nullopt,&tape,nullptr,partial);
                    return evaluate(candidate,phase,eligible) == Status::fail;
                };
                for (int i = 0; i < 5; ++i)
                    if (!retry(vector_tape(initial),"unreported",false,false))
                        throw std::runtime_error("unstable failure");
                VectorReducer<Stream> reducer(initial,high,tc.vector_maximum(),
                    continuation(0,tc.vector_maximum()),root,
                    [&](const Tape& tape, bool eligible, bool partial) {
                        return retry(tape,"shrink",eligible,partial);
                    });
                auto reduced = reducer.run();
                if (!retry(reduced,"final",false,false)) throw std::runtime_error("failure did not reproduce");
                std::rethrow_exception(failure);
            }
            if (tc.choices().size() != 1 || !std::holds_alternative<IntegerChoice>(tc.choices()[0]))
                std::rethrow_exception(failure);
            auto choice = std::get<IntegerChoice>(tc.choices()[0]);
            auto retry = [&](Wide x, const char* phase, bool eligible = false) {
                Tape tape{x};
                TestCase candidate(std::nullopt, &tape);
                return evaluate(candidate,phase,eligible) == Status::fail;
            };
            for (int i = 0; i < 5; ++i)
                if (!retry(choice.value,"unreported")) throw std::runtime_error("unstable failure");
            Wide best = shrink(choice.lo,choice.hi,choice.value,[&](Wide x, bool eligible) {
                return retry(x,"shrink",eligible);
            });
            if (!retry(best,"final")) throw std::runtime_error("failure did not reproduce");
            std::rethrow_exception(failure);
        }
        if (status == Status::pass) ++valid;
        else {
            ++invalid;
            if (valid < 10 && invalid >= 50 &&
                std::find(settings.suppress_health_check.begin(),settings.suppress_health_check.end(),
                          HealthCheck::FilterTooMuch) == settings.suppress_health_check.end())
                throw FailedHealthCheck("filter_too_much");
            if (invalid > 458 + 100*valid) {
                if (!valid) throw Unsatisfiable("no valid cases");
                break;
            }
        }
        proposals.record(tc,!prefix && status == Status::pass && valid >= 10);
        if (tc.choices().empty()) break;
    }
}
} // namespace detail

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
    detail::run(body,settings,[](const TestCase&,const char*,detail::Status,bool) {});
}
} // namespace hegel
