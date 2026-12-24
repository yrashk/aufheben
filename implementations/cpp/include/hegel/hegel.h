#pragma once
// Public API subset based on hegeldev/hegel's C++ frontend (LICENSE.hegel).
#include "integers.h"
#include "counted_shrink.h"
#include <exception>
#include <functional>
#include <utility>
#include <variant>
#include <zlib.h>
#include <array>
#include <arpa/inet.h>
#include <bit>
#include <cmath>
#include <cstdint>
#include <numbers>
#include <numeric>
#include <tuple>
#include <memory>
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
    bool shrink_counted = true;
    bool unit_total = false;
};

namespace detail {
struct Rejected {};
inline double continuation(size_t low, size_t high) {
    return low == high ? 0.99 : 1-1/(2+std::min(double(std::max(low,size_t(5))),double(high-low)/2));
}
class Stream {
    template<class> friend struct FloatSampler;
    template<class S> friend Big sample_big(S&,const Big&,const Big&);
    std::array<double,17> float_weights{};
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

    size_t character_index(size_t n) {
        if (n <= 256) return index(n);
        return unit() < 0.2 ? 256+index(n-256) : index(256);
    }
    bool from_pool(size_t size) { return unit() < std::min(0.5,0.01*size); }
    size_t length(size_t low, size_t high) {
        if (low == high) return low;
        auto u = unit();
        if (!u) return high;
        return low + std::min(high-low,size_t(std::log(u)/std::log(continuation(low,high))));
    }

    bool coin(double p) {
        return (word() & 255) >= std::clamp(uint64_t(256*(1-p)),uint64_t(1),uint64_t(255));
    }

    Stream branch() {
        Stream child({word(), word(), word(), word()});
        child.weights = weights;
        child.float_weights = float_weights;
        return child;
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
        total = 0;
        for (size_t i = 0; i < child.float_weights.size(); ++i) {
            double shape = i == 16 ? 4 : i >= 9 && i < 14 ? 0.125 : 0.25;
            total += child.float_weights[i] = child.gamma(shape);
        }
        for (auto& weight : child.float_weights) weight /= total;
        return child;
    }
};


inline Tape decode_records(std::span<const uint8_t> raw) {
    size_t pos = 0;
    auto length = [&]() {
        if (raw.size()-pos < 4) throw std::invalid_argument("short length");
        uint64_t n = 0;
        for (int i = 0; i < 4; ++i) n |= uint64_t(raw[pos++]) << (8*i);
        return n;
    };
    auto records = [&](auto&& self, unsigned depth) -> Tape {
        if (depth > 100) throw std::invalid_argument("clone depth");
        const auto count = length();
        Tape values;
        for (uint64_t i = 0; i < count; ++i) {
            if (raw.size()-pos < 2) throw std::invalid_argument("truncated choice");
            int type = raw[pos++], tag = raw[pos++];
            if (type == 5) {
                auto start = --pos;
                self(self, depth+1);
                values.emplace_back(CloneRecord{Bytes(raw.begin()+start, raw.begin()+pos)});
            } else if (type == 2) {
                --pos;
                if (raw.size()-pos < 8) throw std::invalid_argument("truncated float choice");
                uint64_t bits = 0;
                for (int i=0;i<8;++i) bits |= uint64_t(raw[pos++])<<(8*i);
                values.emplace_back(FloatBits{bits});
            } else if (type == 4) {
                --pos;
                auto n = length();
                if (n > (raw.size()-pos)/4) throw std::invalid_argument("truncated string choice");
                std::u32string text;
                // V1 records count u32 words. Alphabet membership and
                // scalar validity only apply when text is drawn.
                text.reserve(n);
                for (size_t i = 0; i < n; ++i) text += char32_t(length());
                values.emplace_back(std::move(text));
            } else if (type == 3) {
                --pos; // The second byte belongs to the length.
                auto n = length();
                if (n > raw.size()-pos) throw std::invalid_argument("truncated binary choice");
                values.emplace_back(Bytes(raw.begin()+pos,raw.begin()+pos+n));
                pos += n;
            } else if (type == 1) {
                values.emplace_back(tag != 0);
            } else if (type == 0 && tag <= 10) {
                auto n = tag == 10 ? length() : 1u << (tag % 5);
                if (n > raw.size()-pos) throw std::invalid_argument("invalid integer");
                bool negative = n && (tag < 5 || tag == 10) && (raw[pos+n-1]&128);
                auto end = pos+n;
                while (n && raw[pos+n-1] == (negative ? 255 : 0)) --n;
                if (n > 16 || (n == 16 && bool(raw[pos+15]&128) != negative)) {
                    Big x;
                    mpz_import(x.get_mpz_t(),n,-1,1,0,0,raw.data()+pos);
                    pos = end;
                    if (negative) x -= Big(1)<<(8*n);
                    values.emplace_back(x);
                    continue;
                }
                UWide x = 0;
                for (size_t j = 0; j < n; ++j) x |= UWide(raw[pos++]) << (8*j);
                pos = end;
                if (n < 16 && negative) x |= ~UWide(0) << (8*n);
                values.emplace_back(std::bit_cast<Wide>(x));
            } else throw std::invalid_argument("unsupported choice");
        }
        return values;
    };
    return records(records, 0);
}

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
            if (rc != Z_OK) throw std::invalid_argument("invalid zlib tape");
            bytes.resize(length+1);
            raw.swap(bytes);
            break;
        }
    }
    return decode_records(std::span(raw).subspan(1));
}
} // namespace detail

template<class Source, class Transform> struct Mapped {
    Source source;
    Transform transform;
    template<class F> auto map(F f) const {
        return Mapped<Mapped,F>{*this,std::move(f)};
    }
};

template<class G,class F> struct Filtered { G source; F predicate; };
template<class G,class F> struct FlatMapped { G source; F transform; };

template<class T> class Generator {
    static_assert(std::is_integral_v<T> && sizeof(T) <= 8);
public:
    const T lo, hi;
    template<class F> auto filter(F f) const { return Filtered<Generator,F>{*this,std::move(f)}; }
    template<class F> auto flat_map(F f) const { return FlatMapped<Generator,F>{*this,std::move(f)}; }
    template<class F> auto map(F f) const {
        return Mapped<Generator,F>{*this,std::move(f)};
    }
};
#include "floats.h"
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
template<> class Generator<detail::Bytes> {
public:
    const size_t min_size, max_size;
    template<class F> auto map(F f) const {
        return Mapped<Generator,F>{*this,std::move(f)};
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
struct TextParams {
    size_t min_size = 0;
    std::optional<size_t> max_size = {};
    std::optional<std::string> codec = {};
    std::optional<uint32_t> min_codepoint = {}, max_codepoint = {};
    std::optional<std::vector<std::string>> categories = {}, exclude_categories = {};
    std::optional<std::string> include_characters = {}, exclude_characters = {}, alphabet = {};
};
inline Generator<std::string> text(const TextParams& params = {});
struct CharactersParams {
    std::optional<std::string> codec = {};
    std::optional<uint32_t> min_codepoint = {}, max_codepoint = {};
    std::optional<std::vector<std::string>> categories = {}, exclude_categories = {};
    std::optional<std::string> include_characters = {}, exclude_characters = {};
};
inline Generator<std::string> characters(const CharactersParams& params = {}) {
    return text({1,1,params.codec,params.min_codepoint,params.max_codepoint,
                 params.categories,params.exclude_categories,params.include_characters,
                 params.exclude_characters,{}});
}
struct BinaryParams {
    size_t min_size = 0;
    std::optional<size_t> max_size = {};
};
inline size_t size_limit(size_t low, std::optional<size_t> high) {
    if (high && *high < low) throw std::invalid_argument("empty size range");
    if (high && *high <= size_t(PTRDIFF_MAX)) return *high;
    if (low > size_t(PTRDIFF_MAX)-100) throw std::length_error("minimum size too large");
    return low > 100 ? low+100 : 100;
}
inline Generator<std::vector<uint8_t>> binary(BinaryParams params = {}) {
    return {params.min_size, size_limit(params.min_size,params.max_size)};
}
struct IpAddressesParams { std::optional<int> v = {}; };
inline Generator<std::string> ip_addresses(IpAddressesParams params = {});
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

#include "finite.h"

struct BooleanChoice { double p; bool value, forced, collection = false; };
struct IntegerChoice { detail::Wide lo, hi, value; bool standalone = true; };
struct BigChoice { detail::Big lo, hi, value; };
struct BinaryChoice { size_t min_size, max_size; detail::Bytes value; };
struct StringChoice {
    size_t min_size, max_size;
    detail::Intervals intervals;
    std::u32string value;
};
struct CloneChoice { std::shared_ptr<TestCase> child; };
using Choice = std::variant<BooleanChoice,IntegerChoice,BinaryChoice,StringChoice,FloatChoice,BigChoice,CloneChoice>;
namespace detail {
class TreeBudget;
using Span = std::pair<size_t,size_t>;
using SpanGroup = std::vector<Span>;
}
template<class T> struct Labeled {
    std::string label;
    std::function<T(TestCase&)> generate;
    template<class F> auto map(F f) const {
        return Mapped<Labeled,F>{*this,std::move(f)};
    }
};
class TestCase {
    friend class detail::TreeBudget;
    std::optional<detail::Stream> stream;
    const detail::Tape* tape;
    bool partial;
    bool replaying;
    unsigned depth = 0;
    bool reduce_branches = true;
    bool has_branches = false;
    unsigned open_spans = 0;
    std::shared_ptr<const detail::Tape> child_tape;
    size_t vector_low = 0, vector_limit = 0;
    size_t vector_choices = 0;
    std::optional<detail::Counted> count_config;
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
    // Mutation groups are ordered by the first opening of each label.
    std::map<std::string,size_t> labels;
    std::vector<detail::SpanGroup> spans;
    size_t group(const std::string& label) {
        auto [it,created] = labels.emplace(label,spans.size());
        if (created) spans.emplace_back();
        return it->second;
    }
    void primitive(const char* label) {
        if (!spans.empty()) spans[group(label)].emplace_back(nodes.size()-1,nodes.size());
    }
public:
    explicit TestCase(std::optional<detail::Stream> rng, const detail::Tape* replay = nullptr,
                      const std::vector<Choice>* proposal_source = nullptr, bool incomplete = false,
                      bool explicit_replay = false)
        : stream(rng), tape(replay), partial(incomplete), replaying(explicit_replay), source(proposal_source) {}
    const auto& span_groups() const { return spans; }
    template<class F> auto span(const std::string& label,F generate) {
        const size_t index = group(label), start = nodes.size();
        ++open_spans;
        struct Close {
            TestCase& tc;
            size_t index,start;
            ~Close() { --tc.open_spans; tc.spans[index].emplace_back(start,tc.nodes.size()); }
        } close{*this,index,start};
        return generate();
    }
    template<class T> T draw(const Labeled<T>& g) {
        return span(g.label,[&]{ return g.generate(*this); });
    }
    // One initial counted sequence. The reducer assumes the verdict depends
    // only on the length. Every suffix element is a separate integer draw.
    std::vector<size_t> draw_counted(size_t maximum, bool sized = false) {
        if (!nodes.empty() || (!replaying && maximum>65)) throw std::invalid_argument("expected initial count in 0..65");
        count_config = detail::Counted{maximum,sized};
        auto next = [&](size_t high) {
            return span("integer",[&]{ return integer<size_t>(0,high,true); });
        };
        auto n = next(maximum);
        // The declared interval may be wide even for an empty suffix.
        if (replaying && n > tape->size() - nodes.size())
            throw std::invalid_argument("missing counted elements");
        std::vector<size_t> xs;
        const auto high = count_config->bound(n);
        for (size_t i=0; i<n; ++i) xs.push_back(next(high));
        return xs;
    }
    auto counted() const { return count_config; }
    size_t vector_minimum() const { return vector_low; }
    size_t vector_maximum() const { return vector_choices == nodes.size() ? vector_limit : 0; }
    void assume(bool condition) const { if (!condition) throw detail::Rejected{}; }
    const auto& choices() const { return nodes; }
    bool incomplete() const { return partial; }
    bool interrupted_draw() const { return partial && tape && nodes.size()>=tape->size(); }
    void disable_branch_shrinking() { reduce_branches = false; }
    bool branch_shrinking() const { return reduce_branches; }
    // The parent retains the child so that siblings can be revisited in any
    // order. The reference is valid only for this property invocation.
    TestCase& branch() {
        if (depth >= 100) throw detail::Rejected{};
        std::shared_ptr<const detail::Tape> replay;
        if (tape && (!source || nodes.size()<tape->size())) {
            check_remaining();
            auto record = std::get_if<detail::CloneRecord>(&tape->at(nodes.size()));
            if (!record) throw std::invalid_argument("expected clone");
            replay = std::make_shared<detail::Tape>(detail::decode_records(record->encoded));
        }
        std::optional<detail::Stream> rng;
        if (stream) rng = stream->branch();
        auto child = std::make_shared<TestCase>(rng,replay.get(),nullptr,partial,replaying);
        child->child_tape = std::move(replay);
        child->depth = depth+1;
        has_branches = true;
        nodes.emplace_back(CloneChoice{child});
        return *child;
    }
    detail::Tape consumed() const {
        detail::Tape values;
        values.reserve(nodes.size());
        for (const auto& node : nodes) {
            std::visit([&](const auto& x) {
                if constexpr (std::is_same_v<std::decay_t<decltype(x)>,FloatChoice>)
                    values.emplace_back(detail::FloatBits{std::bit_cast<uint64_t>(x.value)});
                else if constexpr (std::is_same_v<std::decay_t<decltype(x)>,CloneChoice>)
                    values.emplace_back(detail::clone_record(x.child->consumed()));
                else values.emplace_back(x.value);
            },node);
        }
        return values;
    }
    detail::Big big_integer(const detail::Big& lo,const detail::Big& hi) {
        using namespace detail;
        if (hi<lo) throw std::invalid_argument("empty integer range");
        Big value = std::clamp(Big(0),lo,hi);
        if (tape && (!source || nodes.size()<tape->size())) {
            check_remaining();
            auto& v = tape->at(nodes.size());
            if (auto x = std::get_if<Big>(&v)) value = *x;
            else if (auto x = std::get_if<Wide>(&v)) value = big(*x);
            else throw std::invalid_argument("expected integer");
            if (value<lo || value>hi) {
                // A copied endpoint may have changed a later interval.
                // Explicit replays must still obey the supplied bounds.
                if (!source) throw std::invalid_argument("incompatible integer");
                value = std::clamp(Big(0),lo,hi);
                if (value < hi) ++value;
                else if (value > lo) --value;
            }
        } else if (stream) value = sample_big(*stream,lo,hi);
        nodes.push_back(BigChoice{lo,hi,value});
        primitive("int");
        return value;
    }
    template<class Source, class Transform>
    auto draw(const Mapped<Source,Transform>& generator) {
        return std::invoke(generator.transform, draw(generator.source));
    }

    std::string draw(const Generator<std::string>& generator) { return generator.generate(*this); }
    template<class T> T draw(Generator<T> generator) {
        auto draw_integer = [&] { return integer(generator.lo,generator.hi,true); };
        return has_branches && !open_spans ? span("integer",draw_integer) : draw_integer();
    }

private:
    friend Generator<std::string> generators::text(const generators::TextParams&);
    friend Generator<std::string> generators::uuids(generators::UuidsParams);
    friend Generator<std::string> generators::ip_addresses(generators::IpAddressesParams);
    template<class T> T integer(T lo, T hi, bool standalone) {
        T value;
        if (tape && (!source || nodes.size() < tape->size())) {
            check_remaining();
            auto x = std::get_if<detail::Wide>(&(*tape)[nodes.size()]);
            if (x && *x >= lo && *x <= hi) value = T(*x);
            else if (source) {
                value = std::clamp(T(0),lo,hi);
                if (!spans.empty() || !was_simplest()) {
                    if (value < hi) ++value;
                    else if (value > lo) --value;
                }
            } else throw std::invalid_argument("incompatible integer");
        } else {
            value = stream ? T(stream->integer(lo, hi)) :
                             std::clamp(T(0), lo, hi);
        }
        nodes.push_back(IntegerChoice{lo, hi, value, standalone});
        if (standalone) primitive("int");
        return value;
    }
public:
    template<std::floating_point T> T draw(Generator<T> generator) {
        auto spec = generator.spec;
        if (tape && (!source || nodes.size() < tape->size())) {
            check_remaining();
            auto x = std::get_if<detail::FloatBits>(&(*tape)[nodes.size()]);
            if (x && spec.valid(std::bit_cast<double>(x->bits))) {
                spec.value = std::bit_cast<double>(x->bits);
            } else if (source) {
                // A filter retry can shift a proposed prefix across types.
                spec.value = detail::simple_float(spec);
            } else {
                throw std::invalid_argument("incompatible float choice");
            }
        } else if (stream) {
            spec.value = detail::FloatSampler<T>{*stream,spec}.sample();
        } else spec.value = detail::simple_float(spec);
        nodes.emplace_back(spec);
        return T(detail::float_callback(spec,sizeof(T)==4));
    }
    detail::Bytes draw(Generator<detail::Bytes> generator) {
        using detail::Bytes;
        const auto [low,high] = generator;
        Bytes value;
        if (tape && (!source || nodes.size() < tape->size())) {
            check_remaining();
            auto x = std::get_if<Bytes>(&(*tape)[nodes.size()]);
            if (!x || x->size() < low || x->size() > high)
                throw std::invalid_argument("incompatible binary choice");
            value = *x;
        } else if (!stream) {
            value.resize(low);
        } else {
            const size_t pool = 1 + (low == 0 && high > 0) + (low <= 1 && high >= 1);
            if (stream->from_pool(pool)) {
                auto index = stream->index(pool);
                if (!index) value.resize(low);
                else value.push_back(index == pool-1 ? 255 : 0);
            } else {
                value.resize(stream->length(low,high));
                for (auto& b : value) b = uint8_t(stream->word() >> 32);
            }
        }
        nodes.emplace_back(BinaryChoice{low,high,value});
        return value;
    }

    bool draw(Generator<bool> generator) {
        auto p = generator.p;
        std::optional<bool> forced;
        if (p == 0 || p == 1) forced = p == 1;
        // A direct draw alongside a clone contributes both generator and
        // primitive mutation groups. The adapted facade opens its own span.
        auto draw_flag = [&] { return boolean(p,forced,false); };
        return has_branches && !open_spans ? span("boolean",draw_flag) : draw_flag();
    }

    template<class G,class F> auto draw(const Filtered<G,F>& generator) {
        for (int i=0;i<3;++i) {
            auto x = draw(generator.source);
            if (std::invoke(generator.predicate,x)) return x;
        }
        throw detail::Rejected{};
    }
    template<class G,class F> auto draw(const FlatMapped<G,F>& generator) {
        return draw(std::invoke(generator.transform,draw(generator.source)));
    }
    // Keys and values alternate on the tape. Consume all remaining
    // positions without a final forced stop when the pool is exhausted.
    template<class F>
    void sample_indices(size_t n,size_t low,size_t high,bool replacement,F visit) {
        if (low>high || (!replacement && low>n) || (!n && low))
            throw std::invalid_argument("invalid population bounds");
        std::vector<size_t> remaining(n);
        std::iota(remaining.begin(),remaining.end(),0);
        auto p = detail::continuation(low,high);
        for (size_t count=0;!remaining.empty();++count) {
            if (low==high) {
                if (count==high) break;
            } else {
                std::optional<bool> forced;
                if (count<low) forced=true;
                else if (count>=high) forced=false;
                if (!boolean(p,forced,true)) break;
            }
            auto i = draw(generators::integers<size_t>({0,remaining.size()-1}));
            visit(remaining[i]);
            if (!replacement) remaining.erase(remaining.begin()+i);
        }
    }
    template<class T> auto draw(const generators::Population<T>& g) {
        std::vector<size_t> positions;
        sample_indices(g.values.size(),g.low,g.high,g.replacement,
                       [&](size_t i){ positions.push_back(i); });
        if (g.ordered) std::sort(positions.begin(),positions.end());
        std::vector<T> result;
        for (auto i : positions) result.push_back(g.values.at(i));
        return result;
    }

    // Shared by the native facade and the adapted collection handle.
    bool collection_more(size_t low, size_t high, size_t count, size_t rejected) {
        bool stop = rejected > std::max(size_t(3),2*count);
        if (stop && count < low) throw detail::Rejected{};
        if (low == high) return count < high;
        std::optional<bool> forced;
        if (count >= high || stop) forced = false;
        else if (count < low) forced = true;
        return boolean(detail::continuation(low,high),forced,true);
    }

    void finish_vector(size_t low, size_t high, size_t count) {
        bool pair = low == 2 && high == 2 && nodes.size() == 2;
        if (pair || (high > low && nodes.size() == 2*count+1)) {
            vector_low = low;
            vector_limit = high;
            vector_choices = nodes.size();
        }
    }

    template<class G>
    auto draw(const generators::Vectors<G>& generator) {
        using T = decltype(draw(generator.elements));
        const bool first = nodes.empty();
        std::vector<T> values;
        const auto& params = generator.params;
        const size_t low = params.min_size;
        const size_t high = params.max_size.value_or(std::numeric_limits<size_t>::max());
        size_t rejected = 0;
        while (collection_more(low,high,values.size(),rejected)) {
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
        if (first && !params.unique) finish_vector(low,high,values.size());
        return values;
    }

private:
    bool boolean(double p, std::optional<bool> forced, bool collection) {
        bool value = forced.value_or(false);
        // Forced draws occupy one slot even if the old value is absent or has another type.
        if (!(replaying && forced) && tape && (!source || nodes.size() < tape->size())) {
            check_remaining();
            auto next = std::get_if<bool>(&(*tape)[nodes.size()]);
            if (next && (!forced || *next == value)) value = *next;
            else if (!source) throw std::invalid_argument("incompatible Boolean");
            else if (!forced) value = !spans.empty() || !was_simplest();
        } else if (!forced && stream) {
            value = collection ? stream->coin(p) : stream->word() < static_cast<uint64_t>(p * 0x1p64);
        }
        nodes.push_back(BooleanChoice{p,value,forced.has_value(),collection});
        if (!collection) primitive("bool");
        return value;
    }
};

namespace generators {
inline Labeled<detail::Big> big_integers(detail::Big lo,detail::Big hi) {
    if (hi<lo) throw std::invalid_argument("empty integer range");
    return {"integer",[lo,hi](TestCase& tc) { return tc.big_integer(lo,hi); }};
}
}
#include "composition.h"
#include "recursive.h"

inline Generator<std::string> generators::text(const TextParams& params) {
    using namespace detail;
    const auto low = params.min_size, high = size_limit(low,params.max_size);
    if (params.categories || params.exclude_categories)
        throw std::invalid_argument("Unicode category filters are not supported yet");
    if (params.alphabet && (params.codec || params.min_codepoint || params.max_codepoint ||
                            params.include_characters || params.exclude_characters))
        throw std::invalid_argument("alphabet conflicts with character filters");
    Alphabet alphabet(params.alphabet,character_ranges(params.codec,
        params.min_codepoint.value_or(0),params.max_codepoint.value_or(0x10ffff),
        params.include_characters.value_or(""),params.exclude_characters.value_or("")));
    if (!alphabet.size) {
        if (low) throw std::invalid_argument("empty alphabet with positive minimum");
        return {[](TestCase&) { return std::string(); }};
    }
    // Keep repeated pool entries. Each gets its own sampling probability.
    std::vector<std::u32string> pool{std::u32string(low,alphabet.at(0))};
    if (!low && high) pool.emplace_back();
    for (size_t n : {1,2}) if (low <= n && n <= high) pool.emplace_back(n,alphabet.at(0));
    for (const auto& word : string_pool)
        if (low <= word.size() && word.size() <= high && alphabet.contains(word)) pool.push_back(word);
    return {[low,high,alphabet = std::move(alphabet),pool = std::move(pool)](TestCase& tc) {
        std::u32string value;
        if (tc.tape && (!tc.source || tc.nodes.size() < tc.tape->size())) {
            tc.check_remaining();
            auto s = std::get_if<std::u32string>(&(*tc.tape)[tc.nodes.size()]);
            if (!s || s->size() < low || s->size() > high || !alphabet.contains(*s))
                throw std::invalid_argument("incompatible string choice");
            value = *s;
        } else if (!tc.stream) {
            value = pool.front();
        } else {
            auto& stream = *tc.stream;
            if (stream.from_pool(pool.size())) value = pool[stream.index(pool.size())];
            else {
                std::u32string subset;
                size_t n = 1+stream.index(std::min(size_t(10),alphabet.size));
                for (size_t i = 0; i < n; ++i) subset += alphabet.at(stream.character_index(alphabet.size));
                value.resize(stream.length(low,high));
                for (auto& c : value) c = subset[stream.index(n)];
            }
        }
        tc.nodes.emplace_back(StringChoice{low,high,alphabet.ranges,value});
        return utf8(value);
    }};
}

inline Generator<std::string> generators::uuids(UuidsParams params) {
    if (params.version && (*params.version < 1 || *params.version > 5))
        throw std::invalid_argument("uuids version must be between 1 and 5");
    return {[version = params.version](TestCase& tc) {
        // The two internal choices are observable, but neither is a separate
        // generator span eligible for independent mutation.
        const auto word = integers<uint64_t>();
        uint64_t high = tc.integer(word.lo,word.hi,false);
        uint64_t low = tc.integer(word.lo,word.hi,false);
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

namespace detail {
struct AddressBlock { const char* base; unsigned prefix; };
// Network order follows libhegel's special.rs at d5c3c738 (LICENSE.hegel).
inline constexpr AddressBlock v4_blocks[] = {
    {"0.0.0.0",8}, {"10.0.0.0",8}, {"100.64.0.0",10}, {"127.0.0.0",8},
    {"169.254.0.0",16}, {"172.16.0.0",12}, {"192.0.0.0",24}, {"192.0.0.0",29},
    {"192.0.0.8",32}, {"192.0.0.9",32}, {"192.0.0.10",32}, {"192.0.0.170",32},
    {"192.0.0.171",32}, {"192.0.2.0",24}, {"192.31.196.0",24}, {"192.52.193.0",24},
    {"192.88.99.0",24}, {"192.168.0.0",16}, {"192.175.48.0",24}, {"198.18.0.0",15},
    {"198.51.100.0",24}, {"203.0.113.0",24}, {"240.0.0.0",4}, {"255.255.255.255",32}
};
inline constexpr AddressBlock v6_blocks[] = {
    {"::1",128}, {"::",128}, {"::ffff:0:0",96}, {"64:ff9b::",96}, {"64:ff9b:1::",48},
    {"100::",64}, {"2001::",23}, {"2001::",32}, {"2001:1::1",128}, {"2001:1::2",128},
    {"2001:2::",48}, {"2001:3::",32}, {"2001:4:112::",48}, {"2001:10::",28},
    {"2001:20::",28}, {"2001:db8::",32}, {"2002::",16}, {"2620:4f:8000::",48},
    {"fc00::",7}, {"fe80::",10}
};

inline std::string address_string(int family, UWide bits) {
    unsigned char bytes[16];
    for (int i = family == AF_INET ? 3 : 15; i >= 0; --i) {
        bytes[i] = static_cast<unsigned char>(bits);
        bits >>= 8;
    }
    char result[INET6_ADDRSTRLEN];
    if (!inet_ntop(family,bytes,result,sizeof(result))) throw std::runtime_error("invalid address");
    return result;
}
}

inline Generator<std::string> generators::ip_addresses(IpAddressesParams params) {
    if (params.v && *params.v != 4 && *params.v != 6)
        throw std::invalid_argument("ip_addresses version must be 4 or 6");
    return {[version = params.v](TestCase& tc) {
        using namespace detail;
        const bool v4 = version ? *version == 4 : tc.draw(integers<int>({0,1})) == 0;
        const int family = v4 ? AF_INET : AF_INET6;
        UWide bits = 0;
        auto draw = [&](Wide high) { return tc.integer<Wide>(0,high,false); };
        if (!draw(1)) {
            if (v4) {
                for (int i = 0; i < 4; ++i) bits = (bits << 8) | draw(255);
            } else {
                bits = UWide(draw(UINT64_MAX)) << 64;
                bits |= draw(UINT64_MAX);
            }
        } else {
            const auto& block = v4 ? v4_blocks[draw(std::size(v4_blocks)-1)]
                                   : v6_blocks[draw(std::size(v6_blocks)-1)];
            unsigned char bytes[16];
            if (inet_pton(family,block.base,bytes) != 1) throw std::logic_error("invalid network");
            unsigned size = v4 ? 4 : 16;
            for (unsigned i = 0; i < size; ++i) bits = (bits << 8) | bytes[i];
            bits |= draw((Wide(1) << (size*8-block.prefix))-1);
        }
        return address_string(family,bits);
    }};
}

struct FailedHealthCheck : std::runtime_error { using runtime_error::runtime_error; };
struct Unsatisfiable : std::runtime_error { using runtime_error::runtime_error; };

#include "branch_shrink.h"

namespace detail {
// A proposal is consumed before the next one is sampled. Generating the
// whole batch up front would advance the parent stream in the wrong order.
class Proposals {
    std::vector<Choice> source;
    std::vector<SpanGroup> groups;
    Tape original_values;
    std::set<Tape> seen;
    unsigned remaining = 0;
public:
    const auto& original() const { return source; }
    void record(const TestCase& tc, bool fresh_success) {
        if (tc.choices().empty()) return;
        auto values = tc.consumed();
        SpanGroup ints, flags;
        for (size_t i=0; i<tc.choices().size(); ++i) {
            const auto& node = tc.choices()[i];
            if (auto integer = std::get_if<IntegerChoice>(&node)) {
                if (integer->standalone) ints.emplace_back(i,i+1);
            } else if (std::holds_alternative<BigChoice>(node)) {
                ints.emplace_back(i,i+1);
            } else if (auto flag = std::get_if<BooleanChoice>(&node)) {
                if (!flag->collection) flags.emplace_back(i,i+1);
            }
        }
        seen.insert(values);
        if (!fresh_success) return;
        groups.clear();
        if (tc.span_groups().empty()) {
            if (ints.size() >= 2) groups.push_back(std::move(ints));
            if (flags.size() >= 2) {
                // Generator and primitive Boolean spans share their positions.
                groups.push_back(flags);
                groups.push_back(std::move(flags));
            }
        } else {
            for (auto g : tc.span_groups()) {
                std::sort(g.begin(),g.end());
                g.erase(std::unique(g.begin(),g.end()),g.end());
                if (g.size() >= 2) groups.push_back(std::move(g));
            }
        }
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
            auto [a,b] = group[i];
            auto [c,d] = group[j];
            if (a==b || c==d || source[a].index()!=source[c].index()) continue;
            if (auto left = std::get_if<IntegerChoice>(&source[a])) {
                auto right = std::get<IntegerChoice>(source[c]);
                if (left->lo!=right.lo || left->hi!=right.hi) continue;
            } else if (auto left = std::get_if<BigChoice>(&source[a])) {
                auto& right = std::get<BigChoice>(source[c]);
                if (left->lo!=right.lo || left->hi!=right.hi) continue;
            } else if (auto left = std::get_if<BooleanChoice>(&source[a])) {
                if (left->p != std::get<BooleanChoice>(source[c]).p) continue;
            } else if (auto left = std::get_if<FloatChoice>(&source[a])) {
                const auto& right = std::get<FloatChoice>(source[c]);
                if (std::bit_cast<uint64_t>(left->lo) != std::bit_cast<uint64_t>(right.lo) ||
                    std::bit_cast<uint64_t>(left->hi) != std::bit_cast<uint64_t>(right.hi) ||
                    left->smallest != right.smallest || left->nan != right.nan ||
                    left->infinity != right.infinity) continue;
            } else continue;
            Tape values;
            auto append = [&](size_t first,size_t end) {
                values.insert(values.end(),original_values.begin()+first,original_values.begin()+end);
            };
            if (d<=b) {
                // A nested pair extends the outer span at the inner entry.
                append(0,c);
                append(a,original_values.size());
            } else {
                auto [start,stop] = stream.word()>>63 ? group[i] : group[j];
                append(0,a);
                append(start,stop);
                append(b,c);
                append(start,stop);
                append(d,original_values.size());
            }
            if (!seen.contains(values)) return values;
        }
        return std::nullopt;
    }
};
enum class Status { pass, reject, fail };
inline void run(const std::function<void(TestCase&)>& body, Settings settings,
                const std::function<void(const TestCase&,const char*,Status,bool)>& observe) {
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
            if (auto config = tc.counted()) {
                Counts xs;
                for (const auto& node : tc.choices()) {
                    if (auto x = std::get_if<IntegerChoice>(&node)) xs.push_back(x->value);
                    else std::rethrow_exception(failure);
                }
                if (xs.empty() || xs.size()!=xs.front()+1) std::rethrow_exception(failure);
                auto retry = [&](const Counts& values, const char* phase, bool eligible = false) {
                    Tape tape;
                    for (auto x : values) tape.emplace_back(Wide(x));
                    TestCase candidate(std::nullopt,&tape,nullptr,values.size()<=values.front());
                    return evaluate(candidate,phase,eligible)==Status::fail;
                };
                for (int i=0; i<(settings.shrink_counted ? 5 : 4); ++i)
                    if (!retry(xs,"unreported")) throw std::runtime_error("unstable failure");
                if (!settings.shrink_counted) {
                    if (!retry(xs,"final")) throw std::runtime_error("failure did not reproduce");
                    std::rethrow_exception(failure);
                }
                CountedReducer<Stream> reducer(*config,root,[&](const Counts& values,bool eligible) {
                    return retry(values,"shrink",eligible);
                });
                if (!retry(reducer.run(xs,settings.unit_total),"final")) throw std::runtime_error("failure did not reproduce");
                std::rethrow_exception(failure);
            }
            bool pair = tc.vector_minimum() == 2 && tc.vector_maximum() == 2;
            if (pair || (tc.vector_maximum() && tc.choices().size() >= 3)) {
                Values initial;
                Wide high = 0;
                for (size_t i = pair ? 0 : 1; i < tc.choices().size(); i += pair ? 1 : 2) {
                    auto node = std::get_if<IntegerChoice>(&tc.choices()[i]);
                    if (!node || node->lo != 0 || (!initial.empty() && high != node->hi))
                        std::rethrow_exception(failure);
                    high = node->hi;
                    initial.push_back(node->value);
                }
                auto retry = [&](const Tape& tape, const char* phase, bool eligible, bool partial) {
                    TestCase candidate(std::nullopt,&tape,nullptr,partial);
                    return evaluate(candidate,phase,eligible) == Status::fail;
                };
                for (int i = 0; i < 5; ++i)
                    if (!retry(vector_tape(initial,pair),"unreported",false,false))
                        throw std::runtime_error("unstable failure");
                VectorReducer<Stream> reducer(initial,high,tc.vector_minimum(),tc.vector_maximum(),
                    continuation(tc.vector_minimum(),tc.vector_maximum()),root,
                    [&](const Tape& tape, bool eligible, bool partial) {
                        return retry(tape,"shrink",eligible,partial);
                    });
                auto reduced = reducer.run();
                if (!retry(reduced,"final",false,false)) throw std::runtime_error("failure did not reproduce");
                std::rethrow_exception(failure);
            }
            const TestCase* leaf = &tc;
            unsigned depth = 0;
            while (tc.branch_shrinking() && leaf->choices().size()==1) {
                auto branch = std::get_if<CloneChoice>(&leaf->choices().front());
                if (!branch) break;
                leaf = branch->child.get();
                ++depth;
            }
            if (tc.branch_shrinking() && leaf->choices().size()==2) {
                auto trial = [&](const Tape& tape, const char* phase, bool eligible, bool partial) {
                    TestCase candidate(std::nullopt,&tape,nullptr,partial);
                    return evaluate(candidate,phase,eligible)==Status::fail;
                };
                if (shrink_branches(*leaf,depth,trial)) std::rethrow_exception(failure);
            }
            if (std::any_of(tc.choices().begin(),tc.choices().end(),
                    [](const Choice& c){return std::holds_alternative<CloneChoice>(c);}) &&
                (!depth || leaf->choices().size()!=1 ||
                 !(std::holds_alternative<IntegerChoice>(leaf->choices().front()) ||
                   std::holds_alternative<BigChoice>(leaf->choices().front())))) {
                auto tape = tc.consumed();
                for (int i=0;i<5;++i) {
                    TestCase candidate(std::nullopt,&tape);
                    if (evaluate(candidate,i<4 ? "unreported" : "final")!=Status::fail)
                        throw std::runtime_error("unstable branch failure");
                }
                std::rethrow_exception(failure);
            }
            if (leaf->choices().size() != 1) std::rethrow_exception(failure);
            const auto& node = leaf->choices()[0];
            IntegerChoice choice;
            Big offset = 0;
            if (auto scalar = std::get_if<IntegerChoice>(&node)) {
                choice = *scalar;
            } else if (auto wide = std::get_if<BigChoice>(&node)) {
                // Keep one-sided ranges strictly on their original side of
                // zero so the same reflection and bisection passes apply.
                if (wide->lo > 0) offset = wide->lo-1;
                if (wide->hi < 0) offset = wide->hi+1;
                Big lo = wide->lo-offset, hi = wide->hi-offset, value = wide->value-offset;
                if (!lo.fits_slong_p() || !hi.fits_slong_p()) std::rethrow_exception(failure);
                choice = {lo.get_si(),hi.get_si(),value.get_si()};
            } else std::rethrow_exception(failure);
            auto retry = [&](Wide x, const char* phase, bool eligible = false) {
                Tape tape;
                if (std::holds_alternative<BigChoice>(node)) tape.emplace_back(Big(offset+big(x)));
                else tape.emplace_back(x);
                tape = nested_tape(std::move(tape),depth);
                TestCase candidate(std::nullopt, &tape);
                return evaluate(candidate,phase,eligible) == Status::fail;
            };
            for (int i = 0; i < 5; ++i)
                if (!retry(choice.value,"unreported")) throw std::runtime_error("unstable failure");
            Wide best = shrink(choice.lo,choice.hi,choice.value,[&](Wide x, bool eligible) {
                const bool coarse = !depth && choice.lo == 0 && choice.value <= 10 && x == 0;
                return retry(x,"shrink",eligible && !coarse);
            },depth,[&](unsigned level) {
                auto tape = nested_tape({},level);
                TestCase candidate(std::nullopt,&tape,nullptr,true);
                evaluate(candidate,"shrink");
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
        TestCase tc(std::nullopt, &tape, nullptr, false, true);
        // A failure can consume a strict prefix of a decoded tape.
        body(tc);
        throw std::runtime_error("failure did not reproduce");
    }
    detail::run(std::ref(body),settings,[](const TestCase&,const char*,detail::Status,bool) {});
}
} // namespace hegel
