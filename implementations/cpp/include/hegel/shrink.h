#pragma once
#include <zlib.h>
#include "short_deflate.h"
#include "big.h"
#include "text.h"
#include <bit>
#include <map>
#include <functional>
#include <variant>
#include <string>
#include <stdexcept>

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

template<class Current, class Attempt>
void minimize(Current current, Attempt attempt, std::function<void()> on_lower = {}) {
    auto lower = [&](Wide x) {
        if (!attempt(x) && !(x > 0 && attempt(-x))) return false;
        if (on_lower) on_lower();
        return true;
    };
    auto magnitude = [&] { Wide x = current(); return x < 0 ? -x : x; };
    lower(0);
    lower(1);
    if (magnitude() <= 0) return;
    Wide start = magnitude();
    int size = std::bit_width(uint64_t(start));
    search([&](Wide k) { return k < size && lower(start % (Wide(1) << (size-k))); });
    Wide base = magnitude();
    if (base > 255) {
        lower(base >> (std::bit_width(uint64_t(base))-8));
        lower(base & 255);
    }
    while (magnitude() > 0) {
        Wide before = magnitude();
        search([&](Wide k) { return k <= 64 && lower(before >> k); });
        for (int d : {3,5,7,10}) if (magnitude() >= d) lower(magnitude()/d);
        Wide n = magnitude();
        for (int d = 2; d <= 1000 && d*d <= n; ++d) {
            if (n % d) continue;
            if (d > 7) lower(magnitude()/d);
            while (n % d == 0) n /= d;
        }
        if (n > 7) lower(magnitude()/n);
        for (int radix : {10,2}) {
            n = magnitude();
            for (Wide power = radix; power < n && n%power == 0; power *= radix) {
                if (n%(power*radix)) { lower(power); break; }
            }
        }
        for (int step : {2,1}) {
            base = magnitude();
            search([&](Wide k) { return base >= k*step && lower(base-k*step); });
        }
        if (before == magnitude()) break;
    }
    if (magnitude() <= 0) return;
    Wide distance = magnitude();
    int bits = std::bit_width(uint64_t(distance));
    for (int keep = 2, step = 1; bits > 8 && keep < bits; keep += step) {
        Wide prefix = distance >> (bits-keep);
        if (attempt(current() < 0 ? -prefix : prefix)) break;
        if (keep >= 8 && !(keep & (keep-1))) step = keep/2;
    }
}

enum class Mode { reduce, probe, inspect, continuation };
template<class Evaluate>
Wide shrink(Wide lo, Wide hi, Wide best, Evaluate evaluate,
            unsigned depth = 0, std::function<void(unsigned)> interrupt = {}, bool sibling = false) {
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
    auto index = [&](int delta, Wide anchor) {
        // Signs alternate until the shorter side is exhausted.
        Wide paired = std::min(-lo,hi);
        Wide distance = anchor < 0 ? -anchor : anchor;
        Wide j = (distance <= paired ? rank(anchor) : distance+paired) + delta;
        if (j < 0 || j > hi-lo) return;
        Wide x = j <= 2*paired ? (j%2 ? (j+1)/2 : -j/2)
                              : (hi > -lo ? j-paired : paired-j);
        attempt(x,Mode::probe);
    };
    auto bisect = [&] {
        Wide a = 0, b = reflected ? 0 : best;
        while (b-a > 1) {
            Wide mid = (a+b)/2;
            if (attempt(mid)) b = mid;
            else a = mid;
        }
    };
    struct Pass { std::function<void()> run; bool mutation = false; };
    // Bind deletion and individual minimization can bisect different targets.
    std::vector<Pass> passes = {
        {[&] { attempt(0); }},
        {[&] { if (best < 0) attempt(-best); }},
        {[&] { minimize([&] { return best; },attempt); }},
        {bisect}, {[&] {
            Wide before = best;
            bisect();
            if (before == best && best != 0) attempt(best > 0 ? best-1 : best+1, Mode::inspect);
        }},
        {[&] {
            index(1,best);
            attempt(-lo >= hi ? lo : hi, Mode::probe);
        }},
        {[&] {
            Wide anchor = best;
            for (int d = 1; d <= 5; ++d) { index(d,anchor); index(-d,anchor); }
        }, true}
    };
    auto schedule = [&](std::vector<Pass> passes) {
        for (;;) {
            std::vector<Pass> improved, idle;
            for (auto& pass : passes) {
                Wide before = best, previous;
                do {
                    previous = best;
                    pass.run();
                } while (!pass.mutation && previous != best);
                (before == best ? idle : improved).push_back(pass);
            }
            if (improved.empty()) break;
            improved.insert(improved.end(),idle.begin(),idle.end());
            passes.swap(improved);
        }
    };
    if (!depth) schedule(passes);
    else {
        // Each singleton has one direct deletion and eight chunk sizes.
        // Interrupted attempts are observable even for a repeated prefix.
        auto erase = [&](unsigned level) {
            if (level) for (int i=0;i<9;++i) interrupt(level);
        };
        passes.insert(passes.begin()+1,Pass{[&] { erase(depth); }});
        auto descend = [&](auto&& self,unsigned level) -> void {
            if (level==depth) return schedule(passes);
            schedule({{[&] { erase(level); }},
                      {[&] { interrupt(level+1); }},
                      {[&] { self(self,level+1); }}});
        };
        if (sibling) schedule(passes);
        else descend(descend,0);
    }
    return restore(best);
}

using Bytes = std::vector<uint8_t>;
struct FloatBits {
    uint64_t bits;
    auto operator<=>(const FloatBits&) const = default;
};
struct CloneRecord {
    Bytes encoded;
    auto operator<=>(const CloneRecord&) const = default;
};
using Tape = std::vector<std::variant<bool,Wide,Bytes,std::u32string,FloatBits,Big,CloneRecord>>;
inline std::string base64(const Bytes& bytes) {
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

inline void append_records(Bytes& bytes, const Tape& tape) {
    for (int i = 0; i < 4; ++i) bytes.push_back(static_cast<unsigned char>(tape.size() >> (8*i)));
    for (auto& value : tape) {
        if (auto clone = std::get_if<CloneRecord>(&value)) {
            bytes.push_back(5);
            bytes.insert(bytes.end(),clone->encoded.begin(),clone->encoded.end());
            continue;
        }
        if (auto x = std::get_if<FloatBits>(&value)) {
            bytes.push_back(2);
            for (int i=0;i<8;++i) bytes.push_back(uint8_t(x->bits>>(8*i)));
            continue;
        }
        if (auto flag = std::get_if<bool>(&value)) {
            bytes.push_back(1);
            bytes.push_back(*flag);
            continue;
        }
        if (auto text = std::get_if<std::u32string>(&value)) {
            if (text->size() > UINT32_MAX) throw std::length_error("oversized text");
            auto put = [&](uint32_t x) {
                for (int i = 0; i < 4; ++i) bytes.push_back(uint8_t(x >> (8*i)));
            };
            bytes.push_back(4);
            put(uint32_t(text->size()));
            for (auto c : *text) {
                if (!scalar(c)) throw std::invalid_argument("invalid text choice");
                put(c);
            }
            continue;
        }
        if (auto data = std::get_if<Bytes>(&value)) {
            if (data->size() > UINT32_MAX) throw std::length_error("oversized bytes");
            bytes.push_back(3);
            for (int i = 0; i < 4; ++i) bytes.push_back(uint8_t(data->size() >> (8*i)));
            bytes.insert(bytes.end(),data->begin(),data->end());
            continue;
        }
        bytes.insert(bytes.end(),{0,10,0,0,0,0});
        auto start = bytes.size();
        Big x = std::holds_alternative<Big>(value) ? std::get<Big>(value) : big(std::get<Wide>(value));
        Big magnitude = x < 0 ? Big(~x) : x;
        size_t width = bit_length(magnitude)/8+1;
        if (width > UINT32_MAX) throw std::length_error("oversized integer");
        for (int i=0;i<4;++i) bytes[start-4+i] = uint8_t(width>>(8*i));
        bytes.resize(start+width);
        mpz_export(bytes.data()+start,nullptr,-1,1,0,0,magnitude.get_mpz_t());
        if (x < 0) for (size_t i=start;i<bytes.size();++i) bytes[i] ^= 255;
    }
}
inline CloneRecord clone_record(const Tape& tape) {
    CloneRecord record;
    append_records(record.encoded,tape);
    return record;
}
inline Tape nested_tape(Tape tape,unsigned depth) {
    for (unsigned i=0;i<depth;++i) tape = {clone_record(tape)};
    return tape;
}
inline std::string blob(const Tape& tape) {
    Bytes bytes{0};
    append_records(bytes,tape);
    if (bytes.size()-1 <= 1024) {
        auto packed = short_block::pack(std::span(bytes).subspan(1));
        if (!packed.empty()) {
            if (packed.size() >= bytes.size()-1) return base64(bytes);
            packed.insert(packed.begin(),1);
            return base64(packed);
        }
    }
    if (bytes.size()-1 <= (64u << 20)) {
        uLongf size = compressBound(bytes.size()-1);
        std::vector<unsigned char> packed(size+1);
        packed[0] = 1;
        if (compress2(packed.data()+1, &size, bytes.data()+1, bytes.size()-1, 6) == Z_OK
                && size < bytes.size()-1) {
            packed.resize(size+1);
            bytes.swap(packed);
        }
    }
    return base64(bytes);
}
inline std::string integer_blob(Wide x) { return blob(Tape{x}); }
} // namespace hegel::detail
