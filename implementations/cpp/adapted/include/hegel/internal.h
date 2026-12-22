#pragma once
#include "test_case.h"
#include <typeinfo>
namespace hegel::internal {
// Label names from the upstream frontend. The native sampler only needs
// stable grouping within a case, not the C ABI's numeric label IDs.
    enum class LabelName {
        Composite,
        Map,
        FlatMap,
        Filter,
        FilterAttempt,
        Just,
        SampledFrom,
        OneOf,
        Optional,
        Deferred,
        Integers,
        Floats,
        Booleans,
        Text,
        Characters,
        FromRegex,
        FromLark,
        Binary,
        Emails,
        Urls,
        Domains,
        IpAddressesV4,
        IpAddressesV6,
        Uuids,
        Lists,
        Sets,
        Dicts,
        Tuples,
        Array,
        Permutation,
        Subsequence,
        Sample,
        Recursive,
        StatefulRule,
        PoolValuesReusable,
        PoolValuesConsumed,
        Dates,
        Times,
        Datetimes,
        Instants,
        Offsets,
        Zones,
        ZonedDatetimes,
        Durations,
        Spans,
    };
inline constexpr int filter_attempts = 3;
inline uint64_t label(LabelName value) { return static_cast<uint64_t>(value)+1; }
inline uint64_t type_label(const std::type_info& type) { return type.hash_code(); }
inline uint64_t combine_labels(const std::vector<uint64_t>& labels) {
    uint64_t hash = 14695981039346656037ULL;
    for (auto value : labels) hash = (hash ^ value)*1099511628211ULL;
    return hash;
}
inline int64_t draw_integer(const TestCase& tc, int64_t lo, int64_t hi) {
    return tc.state().draw(aufheben_cpp::generators::integers<int64_t>({lo,hi}));
}
inline uint64_t draw_integer_unsigned(const TestCase& tc, uint64_t lo, uint64_t hi) {
    return tc.state().draw(aufheben_cpp::generators::integers<uint64_t>({lo,hi}));
}
inline bool draw_boolean(const TestCase& tc, double p) {
    return tc.state().draw(aufheben_cpp::generators::weighted_booleans(p));
}
inline double draw_float(const TestCase& tc, uint32_t width, double lo, double hi, bool nan,
                         bool inf, bool exclude_lo, bool exclude_hi, double smallest) {
    auto draw = [&]<class T>() {
        if (exclude_lo) lo = std::nextafter(T(lo), std::numeric_limits<T>::infinity());
        if (exclude_hi) hi = std::nextafter(T(hi), -std::numeric_limits<T>::infinity());
        if (lo > hi) throw std::invalid_argument("empty float interval");
        return tc.state().draw(aufheben_cpp::Generator<T>{{lo,hi,smallest,0,nan,inf}});
    };
    if (width == 32) return draw.template operator()<float>();
    return draw.template operator()<double>();
}
inline void draw_integer_bytes(const TestCase&, const uint8_t*, const uint8_t*, size_t, uint8_t*) {
    throw std::invalid_argument("integer widths above 64 bits are unsupported");
}
}

namespace hegel::internal {
inline constexpr uint64_t no_max_size = std::numeric_limits<uint64_t>::max();

// A successful more() reserves one element. A duplicate releases the
// reservation while keeping the draw and the rejection in the history.
class CollectionHandle {
    size_t low_, high_, count_ = 0, rejected_ = 0;
    bool first_;
public:
    CollectionHandle(const TestCase& tc, size_t low, size_t high)
        : low_(low), high_(high), first_(tc.state().choices().empty()) {
        if (low > high) throw std::invalid_argument("empty collection size range");
    }
    bool more(const TestCase& tc) {
        if (!tc.state().collection_more(low_,high_,count_,rejected_)) return false;
        ++count_;
        return true;
    }
    void reject(const TestCase&, std::string_view) {
        if (!count_) throw std::logic_error("no collection element to reject");
        --count_;
        ++rejected_;
    }
    void finish_vector(const TestCase& tc) const {
        if (first_) tc.state().finish_vector(low_,high_,count_);
    }
};
}
