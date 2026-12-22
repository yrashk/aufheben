#pragma once
#include "integers.h"
#include <bit>
#include <map>
#include <string>

namespace hegel::detail {
// The same ordinal covers both signs, with positive winning a tie.
inline Wide rank(Wide x) { return x < 0 ? -2*x : 2*x - (x > 0); }

template<class Attempt>
void search(Attempt attempt) {
    Wide k = 1;
    while (attempt(k)) k = k < 5 ? k+1 : k*2;
    if (k <= 5) return;
    Wide a = k/2, b = k;
    while (b-a > 1) {
        Wide mid = (a+b)/2;
        if (attempt(mid)) a = mid;
        else b = mid;
    }
}

template<class Attempt>
void minimize(Wide& best, Attempt attempt) {
    auto lower = [&](Wide x) { return attempt(x) || (x > 0 && attempt(-x)); };
    lower(0);
    lower(1);
    if (best <= 0) return;
    Wide start = best;
    int size = std::bit_width(uint64_t(start));
    search([&](Wide k) { return k < size && lower(start % (Wide(1) << (size-k))); });
    Wide base = best;
    if (base > 255) {
        lower(base >> (std::bit_width(uint64_t(base))-8));
        lower(base & 255);
    }
    while (best > 0) {
        Wide before = best;
        search([&](Wide k) { return k <= 64 && lower(before >> k); });
        for (int d : {3,5,7,10}) if (best >= d) lower(best/d);
        Wide n = best;
        for (int d = 2; d <= 1000 && d*d <= n; ++d) {
            if (n % d) continue;
            if (d > 7) lower(best/d);
            while (n % d == 0) n /= d;
        }
        if (n > 7) lower(best/n);
        for (int radix : {10,2}) {
            n = best;
            for (Wide power = radix; power < n && n%power == 0; power *= radix) {
                if (n%(power*radix)) { lower(power); break; }
            }
        }
        for (int step : {2,1}) {
            base = best;
            search([&](Wide k) { return base >= k*step && lower(base-k*step); });
        }
        if (before == best) break;
    }
    if (best <= 0) return;
    Wide distance = best;
    int bits = std::bit_width(uint64_t(distance));
    for (int keep = 2, step = 1; bits > 8 && keep < bits; keep += step) {
        if (attempt(distance >> (bits-keep))) break;
        if (keep >= 8 && !(keep & (keep-1))) step = keep/2;
    }
}

enum class Mode { reduce, probe, inspect };
template<class Evaluate>
Wide shrink(Wide lo, Wide hi, Wide best, Evaluate evaluate) {
    const Wide origin = std::clamp(Wide(0),lo,hi);
    const bool reflected = hi < 0;
    auto restore = [&](Wide distance) { return origin + (reflected ? -distance : distance); };
    best = reflected ? origin-best : best-origin;
    hi = reflected ? origin-lo : hi-origin;
    lo = reflected ? 0 : lo-origin;
    std::map<Wide,bool> failures{{best,true}};
    auto attempt = [&](Wide x, Mode mode = Mode::reduce) {
        if (x == best) return true;
        bool better = rank(x) < rank(best);
        if (x < lo || x > hi || (!better && mode == Mode::reduce)) return false;
        bool eligible = better && mode != Mode::inspect;
        auto [it, fresh] = failures.try_emplace(x, false);
        if (fresh) it->second = evaluate(restore(x),eligible);
        if (!eligible || !it->second) return false;
        best = x;
        return true;
    };
    auto index = [&](int delta, Mode mode = Mode::inspect) {
        Wide j = (lo == 0 ? best : rank(best)) + delta;
        if (j >= 0) attempt(lo == 0 ? j : j%2 ? (j+1)/2 : -j/2,mode);
    };
    Wide original, previous;
    do {
        original = best;
        attempt(0);
        do {
            previous = best;
            minimize(best,attempt);
        } while (previous != best);
        do {
            previous = best;
            // The reference's ascending bisection has no probes below its target.
            Wide a = 0, b = reflected ? 0 : best;
            while (b-a > 1) {
                Wide mid = (a+b)/2;
                if (attempt(mid)) b = mid;
                else a = mid;
            }
        } while (previous != best);
        index(1, Mode::probe);
        attempt(lo ? lo : hi, Mode::probe);
        for (int i = 1; i <= 5; ++i) { index(i); index(-i); }
    } while (best != original);
    return restore(best);
}

inline std::string integer_blob(Wide x) {
    std::vector<unsigned char> bytes{0,1,0,0,0,0,10,0,0,0,0};
    while (x < -128 || x > 127) {
        bytes.push_back(static_cast<unsigned char>(x));
        x >>= 8;
    }
    bytes.push_back(static_cast<unsigned char>(x));
    bytes[7] = static_cast<unsigned char>(bytes.size()-11);
    constexpr char alphabet[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    std::string encoded;
    unsigned acc = 0, bits = 0;
    for (auto b : bytes) {
        acc = (acc << 8) | b;
        bits += 8;
        while (bits >= 6) {
            bits -= 6;
            encoded += alphabet[(acc >> bits) & 63];
        }
    }
    if (bits) encoded += alphabet[(acc << (6-bits)) & 63];
    while (encoded.size()%4) encoded += '=';
    return encoded;
}
} // namespace hegel::detail
