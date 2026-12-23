#pragma once
#include "vector_shrink.h"
#include <bit>

namespace hegel::detail {
struct Counted {
    size_t maximum;
    bool sized;
    size_t bound(size_t n) const { return sized && n ? maximum/n : maximum; }
};

// Count-only predicates on a single counted sequence. Every attempt invokes
// the original property, including attempts with an incomplete suffix.
using Counts = std::vector<size_t>;
template<class Random>
class CountedReducer {
    Counted config;
    Random& rng;
    std::function<bool(const Counts&,bool)> evaluate;
    std::set<Counts> seen;

    static Counts zeros(size_t n) {
        Counts xs(n+1);
        xs[0] = n;
        return xs;
    }
    static Counts replace(Counts xs, size_t i, size_t value) {
        xs.at(i) = value;
        return xs;
    }
    static Counts duplicates(const Counts& xs) {
        Counts groups;
        for (auto x : xs)
            if (x && std::count(xs.begin(),xs.end(),x)>1 &&
                std::find(groups.begin(),groups.end(),x)==groups.end())
                groups.push_back(x);
        return groups;
    }

    // A continuation consumes a fresh child stream even for a complete tape.
    bool probe(Counts xs, size_t extra = 0, bool eligible = false) {
        if (extra) {
            auto child = rng.spawn();
            auto hi = config.bound(xs.front());
            for (size_t i=0; i<extra && xs.size()<=xs.front(); ++i)
                xs.push_back(child.integer(0,hi));
        }
        seen.insert(xs);
        return evaluate(xs,eligible);
    }
    void attempt(const Counts& xs, bool eligible = false) {
        if (!seen.contains(xs) && !probe(xs,0,eligible) && eligible)
            throw std::runtime_error("expected count-only failure");
    }

    void empty(const Counts& initial) {
        size_t n = initial.front();
        if (n>10) {
            // The coarse pass cannot zero a large count. Try small elements
            // separately, then reduce repeated values as a group.
            for (size_t i=1; i<=n; ++i)
                if (initial[i] && initial[i]<=10) probe(replace(initial,i,0));
            auto best = initial;
            for (auto x : duplicates(initial)) {
                if (x==n) break;
                std::replace(best.begin(),best.end(),x,size_t(0));
                attempt(best,true);
            }
            attempt({0},true);
        }
        for (int round=0; round< (n>10 ? 2 : 1); ++round) {
            if (config.maximum) probe({1},16);
            if (config.maximum>1) probe({config.maximum},16);
            for (int pass=0; pass<6; ++pass)
                for (size_t k=2; k<config.maximum && k<6; ++k)
                    if (k!=n) probe({k});
        }
    }

    void many(Counts best) {
        const size_t m = best.front(), hi = config.bound(m);
        Counts before;
        do {
            before = best;
            for (auto x : duplicates(before)) {
                if (x==m) {
                    for (size_t k : {m/2,m-2,m-1}) {
                        Counts shorter(best.begin(),best.begin()+k+1);
                        std::replace(shorter.begin(),shorter.end(),m,k);
                        attempt(shorter);
                    }
                }
                if (std::count(best.begin()+1,best.end(),x)>=2) {
                    std::replace(best.begin()+1,best.end(),x,size_t(0));
                    attempt(best,true);
                }
            }
        } while (before!=best);
        for (size_t i=1; i<=m; ++i) {
            best[i] = 0;
            attempt(best,true);
        }
        for (size_t i=m>8 ? m-8 : 1; i<m; ++i) {
            auto prefix = zeros(m-1);
            prefix.resize(i+1);
            auto it = seen.lower_bound(prefix);
            if (it==seen.end() || it->size()<prefix.size() ||
                !std::equal(prefix.begin(),prefix.end(),it->begin()))
                attempt(prefix);
        }
        // Integer search, suffix deletion and redistribution to later choices.
        for (size_t k : Counts{1,m-std::bit_floor(m),m/2,m/3,m/5,m/7,m/10,m-2,m-1})
            if (k) attempt(zeros(k));
        for (size_t i=0; i<8 && i<m; ++i) {
            for (size_t k=m/2; k<m; k=std::max(k+1,(m+k)/2)) {
                if (!i) attempt(zeros(k));
                else if (i<=k && m-k<=hi) attempt(replace(zeros(k),i,m-k));
            }
        }
        for (size_t i=1; i<4 && i<m; ++i)
            for (auto x : Counts{2,4,3,7,8,hi})
                if (x<=hi) attempt(replace(zeros(m-1),i,x));
    }

    void sweep(size_t n, size_t m, bool changed, size_t floor) {
        const size_t hi = config.bound(m);
        auto base = zeros(m);
        if (floor) base[1] = floor;
        for (int round=0; round<(changed ? 2 : 1); ++round) {
            if (m<config.maximum) probe(replace(base,0,m+1),16);
            if (m+1<config.maximum) probe(replace(base,0,config.maximum),16);
            for (size_t i=1; i<=m; ++i) {
                for (auto x : Counts{floor+1,hi}) {
                    if (x>hi) continue;
                    auto xs = replace(base,i,x);
                    if (!seen.contains(xs)) probe(xs,16);
                }
            }
            for (int pass=0; pass<6; ++pass) {
                for (size_t delta=1; delta<=5; ++delta) {
                    auto k = m+delta;
                    if (k<=config.maximum) {
                        if (delta!=1 && k!=config.maximum && (k!=n || changed))
                            probe(replace(base,0,k));
                        if (config.bound(k)!=hi)
                            for (int j=0; j<5; ++j) probe({k},m);
                    }
                    if (m>=3 && m>delta) attempt(zeros(m-delta));
                }
                for (size_t i=1; i<=m; ++i)
                    for (size_t x=floor+1; x<=floor+5 && x<=hi; ++x)
                        attempt(replace(base,i,x));
            }
        }
    }

public:
    CountedReducer(Counted config, Random& rng, std::function<bool(const Counts&,bool)> evaluate)
        : config(config), rng(rng), evaluate(std::move(evaluate)) {}

    Counts run(const Counts& initial, bool unit = false) {
        seen.insert(initial);
        const size_t n = initial.front();
        if (unit && (!n || initial[1]==0))
            throw std::runtime_error("unit reduction requires a positive first reading");
        if (!n || n>10 || probe({0})) {
            empty(initial);
            return {0};
        }
        if (config.maximum>10) throw std::runtime_error("unsupported positive count reduction");
        // Find the first failing prefix. Retry each shorter passing count
        // three times with independent suffixes.
        auto prefix = [&](size_t k) {
            return replace(Counts(initial.begin(),initial.begin()+k+1),0,k);
        };
        size_t m = 1;
        for (; m<n; ++m) {
            if (probe(prefix(m),0,true)) break;
            for (int i=0; i<3; ++i) probe({m},16);
        }
        auto best = prefix(m);
        for (size_t i=1; i<=m; ++i) attempt(replace(best,i,0));
        if (unit && initial[1]>1) {
            if (initial[1]!=n) for (int pass=0; pass<2; ++pass) probe({initial[1]});
            attempt({1,1},true);
        }
        if (m==2) {
            if (best[1]==2) attempt({1,1});
            if (best[1] && best[2]) attempt(zeros(2),true);
            auto hi = config.bound(2);
            for (auto x : Counts{0,1,2,4,3,7,8,hi})
                if (x<=hi) attempt({1,x});
        } else if (m>=3) many(best);
        auto minimum = zeros(m);
        if (unit) minimum[1]=1;
        sweep(n,m,best!=minimum,unit ? 1 : 0);
        return minimum;
    }
};
} // namespace hegel::detail
