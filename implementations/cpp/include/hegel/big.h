#pragma once
#include "integers.h"
#include <gmpxx.h>
#include <limits>
#include <stdexcept>

namespace hegel::detail {
using Big = mpz_class;
inline Big big(Wide n) {
    UWide u = n < 0 ? -UWide(n) : UWide(n);
    Big value;
    mpz_import(value.get_mpz_t(),1,1,sizeof(u),0,0,&u);
    return n < 0 ? -value : value;
}
inline unsigned bit_length(const Big& x) {
    return x == 0 ? 0 : mpz_sizeinbase(x.get_mpz_t(),2);
}

template<class Stream>
Big sample_big(Stream& r, const Big& lo, const Big& hi) {
    if (lo==hi) return lo;
    static const Pools pools;
    static const Big boundary = Big(1)<<127;
    Big width = hi-lo;
    bool wide = lo < -boundary || hi >= boundary;
    double u = r.unit();
    auto filter = [&](const auto& xs) {
        std::vector<Big> values;
        for (Wide n : xs) {
            Big v = big(n);
            if (lo <= v && v <= hi) values.push_back(v);
        }
        return values;
    };
    if (!wide && width < 256) {
        std::set<Big> values{lo,hi};
        for (auto xs : {&pools.special,&pools.diffuse})
            for (auto& v : filter(*xs)) values.insert(v);
        if (u < std::min(0.5,0.01*values.size()))
            return *std::next(values.begin(),r.index(values.size()));
    } else {
        double cut = r.weights[0];
        if (u < cut) {
            std::vector<Big> values{lo,hi};
            if (width > 1) values.emplace_back(lo+1);
            if (width > 2) values.emplace_back(hi-1);
            return values[r.index(values.size())];
        }
        cut += r.weights[1];
        if (u < cut) {
            auto values = filter(pools.special);
            if (!values.empty()) return values[r.index(values.size())];
        }
        if (u < cut+r.weights[2]) {
            std::vector<Big> values;
            if (!wide) values = filter(pools.diffuse);
            else {
                for (unsigned i=1;i<=std::min(128u,bit_length(width));++i) {
                    Big p = Big(1)<<i;
                    if (lo<=p && p<=hi) values.push_back(p);
                    if (lo<=-p && -p<=hi) values.emplace_back(-p);
                }
                std::sort(values.begin(),values.end());
            }
            if (!values.empty()) return values[r.index(values.size())];
        }
    }
    if (wide) {
        Big center = std::clamp(Big(0),lo,hi), below = center-lo, above = hi-center;
        Big extent = std::max(below,above), magnitude = 0;
        double a = cdf(-0.5), b = cdf(std::min(extent.get_d(),std::numeric_limits<double>::max())+0.5);
        Big sample(std::round(inverse(a+r.unit()*(b-a))));
        unsigned bits = std::min(bit_length(extent),bit_length(sample));
        if (bits) {
            Big base = Big(1)<<(bits-1);
            Big room = std::min(Big(base-1),Big(extent-base));
            unsigned n = bit_length(room);
            do {
                magnitude = 0;
                for (unsigned i=0;i<n;i+=8)
                    magnitude |= Big((r.word()>>32)&255)<<i;
                magnitude &= (Big(1)<<n)-1;
            } while (magnitude>room);
            magnitude += base;
        }
        if (magnitude<=below && (magnitude>above || r.word()>>63)) return center-magnitude;
        return center+magnitude;
    }
    double a = cdf(lo.get_d()-0.5), b = cdf(hi.get_d()+0.5);
    if (b-a>=1e-13)
        return std::clamp(Big(std::round(inverse(a+r.unit()*(b-a)))),lo,hi);
    // Inclusive 128-bit multiply-high fallback, low word first.
    Big size = Big(1)<<128, count = width+1;
    auto product = [&]() -> Big {
        Big low = r.word(), high = r.word();
        return (low+(high<<64))*count;
    };
    Big p = product();
    if (p%size > size-count) p += product()>>128;
    return lo+(p>>128);
}
}
