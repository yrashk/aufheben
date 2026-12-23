#pragma once

// Included in namespace hegel after TestCase. Coordinates are ordered by
// tape position. Only the original callback knows the order of sibling draws.
namespace detail {
using BranchTrial = std::function<bool(const Tape&,const char*,bool,bool)>;

inline std::optional<BigChoice> branch_integer(const Choice& node) {
    if (auto n = std::get_if<BigChoice>(&node)) return *n;
    if (auto n = std::get_if<IntegerChoice>(&node))
        return BigChoice{big(n->lo),big(n->hi),big(n->value)};
    return std::nullopt;
}

// A pair of independent child cursors. Cache only complete pairs. Each
// structural deletion interrupts at the first missing branch or choice.
inline Tape shrink_siblings(const std::array<BigChoice,2>& leaves, const BranchTrial& trial) {
    using Pair = std::array<Big,2>;
    Pair best{leaves[0].value,leaves[1].value}, initial = best;
    std::map<Pair,bool> cache{{best,true}};
    auto tape = [](const Pair& pair, unsigned empty=0) {
        Tape result;
        for (int i : {0,1}) result.emplace_back(clone_record((empty & (1u<<i)) ? Tape{} : Tape{pair[i]}));
        return result;
    };
    auto cut = [&](unsigned empty) { trial(tape(best,empty),"shrink",false,true); };
    auto structural = [&](bool first) {
        auto& [a,b] = best;
        auto& [left,right] = leaves;
        Big prefix = b;
        // Resolve the donor against the first child's constraints before
        // looking it up. An already tried prefix suppresses both deletions.
        if (first && (b<left.lo || b>left.hi)) {
            prefix = std::clamp(Big(0),left.lo,left.hi);
            if (b!=std::clamp(Big(0),right.lo,right.hi) && left.lo<left.hi)
                prefix += prefix==left.hi ? -1 : 1;
        }
        if (std::none_of(cache.begin(),cache.end(),[&](const auto& e) { return e.first[0]==prefix; })) {
            Tape single{clone_record({b})};
            for (int i=0;i<2;++i) trial(single,"shrink",false,true);
        }
        if (a==b) cut(3);
        cut(3);
        cut(1);
        cut(2);
    };
    auto descend = [&] {
        for (int i : {0,1}) {
            auto& n = leaves[i];
            Big offset = 0;
            if (n.lo>0) offset = n.lo-1;
            if (n.hi<0) offset = n.hi+1;
            Big lo = n.lo-offset, hi = n.hi-offset, current = best[i]-offset;
            if (!lo.fits_slong_p() || !hi.fits_slong_p())
                throw std::invalid_argument("unsupported sibling width");
            Wide x = shrink(lo.get_si(),hi.get_si(),current.get_si(),[&](Wide v,bool eligible) {
                Pair pair = best;
                pair[i] = offset+big(v);
                auto [it,fresh] = cache.try_emplace(pair,false);
                if (fresh) it->second = trial(tape(pair),"shrink",eligible,false);
                return it->second;
            },1,[&](unsigned) { cut(1u<<i); },true);
            best[i] = offset+big(x);
        }
    };
    structural(true);
    Pair prior;
    do { prior = best; descend(); } while (best!=prior);
    if (best!=initial) {
        descend();
        structural(false);
    }
    return tape(best);
}

// Two choices inside one leaf. Keep arbitrary-precision endpoints, and
// compare signed distances from the common simplest value lexicographically.
class BranchPairReducer {
    using Pair = std::array<Wide,2>;
    using Pass = std::function<void()>;
    const BranchTrial& trial;
    unsigned depth;
    Big origin;
    bool reflected;
    Wide lo;
    Pair hi,best,checkpoint;
    std::map<Pair,bool> cache;
    unsigned changes = 0, improvements = 0;

    static Wide magnitude(Wide x) { return x<0 ? -x : x; }
    static Wide sign(Wide x) { return x<0 ? -1 : 1; }
    Big restore(Wide x) const { return origin+big(reflected ? -x : x); }
    Tape tape(Pair p) const { return nested_tape({restore(p[0]),restore(p[1])},depth); }
    bool attempt(Pair p, Mode mode = Mode::reduce) {
        if (improvements>=500 || p[0]<lo || p[0]>hi[0] || p[1]<lo || p[1]>hi[1]) return false;
        int i = best[0]==p[0] ? 1 : 0;
        bool simpler = rank(p[i])<rank(best[i]);
        if (!simpler && mode==Mode::reduce) return false;
        auto [it,fresh] = cache.try_emplace(p,false);
        if (fresh || mode==Mode::continuation)
            it->second = trial(tape(p),"shrink",simpler,false);
        if (!simpler || !it->second) return false;
        ++improvements;
        best = p;
        for (int j : {0,1}) if (best[j]!=checkpoint[j]) changes |= 1u<<j;
        return true;
    }
    bool replace(int i,Wide x) {
        if (best[i]==x) return true;
        auto p = best;
        p[i] = x;
        return attempt(p);
    }
    Wide index(Wide x) const {
        Wide paired = std::min(-lo,hi[0]);
        return magnitude(x)<=paired ? rank(x) : magnitude(x)+paired;
    }
    Wide value(Wide j) const {
        Wide paired = std::min(-lo,hi[0]);
        if (j<=2*paired) return j%2 ? (j+1)/2 : -j/2;
        return lo==0 || hi[0]>-lo ? j-paired : paired-j;
    }
    void probe(int i,Wide j) {
        if (j<0 || j>hi[i]-lo) return;
        auto p = best;
        p[i] = value(j);
        attempt(p,Mode::probe);
    }
    void offset() {
        auto [a,b] = best;
        if (changes!=3 || !a || !b) return;
        for (int dir : {1,-1}) {
            if (dir<0 && lo>=0) break;
            search([&](Wide k) {
                return k<=std::min(magnitude(a),magnitude(b)) &&
                    attempt({dir*(a-sign(a)*k),dir*(b-sign(b)*k)});
            });
        }
        changes = 0;
        checkpoint = best;
    }
    void duplicates() {
        if (!best[0] || best[0]!=best[1]) return;
        attempt({0,0});
        Wide x = best[0], dir = sign(x);
        search([&](Wide k) {
            Wide v = k>=63 ? 0 : dir*(magnitude(x)>>k);
            return attempt({v,v});
        });
        for (int step : {2,1}) if (best[0]) search([&](Wide k) {
            Wide v = best[0]-dir*k*step;
            return attempt({v,v});
        });
    }
    void trivial() { replace(0,0); replace(1,0); }
    void reorder() {
        auto [x,y] = best;
        if (rank(y)>=rank(x)) return;
        if (x<=hi[1]) attempt({y,x});
        else {
            // Both integer spans can offer the same incompatible donor.
            Pair repaired{y,std::min<Wide>(1,hi[1])};
            if (!attempt(repaired,Mode::continuation)) attempt(repaired,Mode::continuation);
        }
    }
    void interrupt(unsigned level,Tape prefix = {}) {
        trial(nested_tape(std::move(prefix),level),"shrink",false,true);
    }
    void deletions() {
        Big donor = restore(best[1]>hi[0] ? std::min<Wide>(1,hi[0]) : best[1]);
        interrupt(depth);
        interrupt(depth,{donor});
        interrupt(depth,{restore(best[0])});
        for (int width=8;width>1;--width) interrupt(depth);
        interrupt(depth,{donor});
    }
    void bisect() {
        if (reflected) return;
        for (int i : {0,1}) {
            Wide a = 0, b = best[i];
            while (b-a>1) {
                Wide mid = (a+b)/2;
                if (replace(i,mid)) b = mid;
                else a = mid;
            }
        }
    }
    void transfer() {
        // Preserve the sum as the first coordinate moves towards zero.
        Wide x = best[0], sum = x+best[1];
        if (!x || attempt({0,sum})) return;
        Wide a = 0, b = magnitude(x);
        while (b-a>1) {
            Wide mid = (a+b)/2, v = sign(x)*mid;
            if (attempt({v,sum-v})) b = mid;
            else a = mid;
        }
    }
    void bump() {
        auto [x,y] = best;
        Wide j = index(x);
        if (!j) return;
        if (x<0) attempt({-x,-y});
        Wide limit = hi[1]-lo;
        for (Wide a : {Wide(0),value(j-1)}) {
            attempt({a,y});
            attempt({a,0});
            bool found = false;
            for (int k : {1,2,4}) {
                Wide b = index(y)+k;
                if (b<=limit && attempt({a,value(b)})) { found=true; break; }
            }
            if (!found) {
                for (int k=1;k<=128 && k<=limit;k*=2) {
                    attempt({a,value(k-1)});
                    attempt({a,value(k)});
                }
                attempt({a,value(limit)});
            }
            if (j==1) break;
        }
    }
    void repeat(const Pass& pass) {
        Pair before;
        do { before = best; pass(); } while (best!=before);
    }
    void schedule(std::vector<Pass> passes) {
        for (;;) {
            std::vector<Pass> improved,idle;
            for (auto& pass : passes) {
                auto before = best;
                pass();
                (best==before ? idle : improved).push_back(pass);
            }
            if (improved.empty()) return;
            improved.insert(improved.end(),idle.begin(),idle.end());
            passes.swap(improved);
        }
    }
    void descend(unsigned level) {
        if (level<depth) {
            schedule({
                [&] { if (level) for (int i=0;i<9;++i) interrupt(level); },
                [&] { interrupt(level+1); },
                [&] { repeat([&] { descend(level+1); }); }
            });
            return;
        }
        schedule({
            [&] { repeat([&] { duplicates(); }); },
            [&] { repeat([&] { trivial(); }); },
            [&] { reorder(); }, [&] { deletions(); },
            [&] { attempt({0,0}); repeat([&] { trivial(); }); },
            [&] {
                for (int i : {0,1}) {
                    replace(i,0);
                    if (best[i]<0) replace(i,-best[i]);
                }
            },
            [&] { repeat([&] {
                for (int i : {0,1})
                    minimize([&] { return best[i]; },[&](Wide v) { return replace(i,v); },[&] { offset(); });
            }); },
            [&] { repeat([&] { bisect(); }); }, [&] { offset(); },
            [&] { repeat([&] { transfer(); }); },
            [&] {
                auto [x,y] = best;
                search([&](Wide k) {
                    return k<=magnitude(x) && attempt({x-sign(x)*k,y-sign(x)*k});
                });
            },
            [&] { bump(); },
            [&] {
                for (int i : {0,1}) {
                    probe(i,index(best[i])+1);
                    probe(i,hi[i]-lo);
                }
            },
            [&] {
                for (int i : {0,1}) {
                    Wide anchor = index(best[i]);
                    for (int d=1;d<=5;++d) { probe(i,anchor+d); probe(i,anchor-d); }
                }
            }
        });
    }
public:
    BranchPairReducer(const BigChoice& a,const BigChoice& b,unsigned levels,const BranchTrial& evaluate)
        : trial(evaluate), depth(levels), origin(std::clamp(Big(0),a.lo,a.hi)), reflected(a.hi<0) {
        if (a.lo!=b.lo || (a.lo!=0 && a.hi!=b.hi))
            throw std::invalid_argument("incompatible pair bounds");
        auto distance = [&](const Big& x) -> Wide {
            Big d = x-origin;
            if (abs(d)>(Big(1)<<60)) throw std::invalid_argument("unsupported pair width");
            return reflected ? -d.get_si() : d.get_si();
        };
        lo = reflected ? 0 : distance(a.lo);
        hi = {distance(reflected ? a.lo : a.hi),distance(reflected ? b.lo : b.hi)};
        best = checkpoint = {distance(a.value),distance(b.value)};
        cache.emplace(best,true);
    }
    Tape run() { descend(0); return tape(best); }
};

inline bool shrink_branches(const TestCase& leaf,unsigned depth,const BranchTrial& trial) {
    std::array<BigChoice,2> leaves;
    for (int i : {0,1}) {
        const Choice* n = &leaf.choices()[i];
        if (!depth) {
            auto child = std::get_if<CloneChoice>(n);
            if (!child || child->child->choices().size()!=1) return false;
            n = &child->child->choices().front();
        }
        auto integer = branch_integer(*n);
        if (!integer) return false;
        leaves[i] = *integer;
    }
    Tape initial = nested_tape(leaf.consumed(),depth);
    for (int i=0;i<5;++i)
        if (!trial(initial,"unreported",false,false)) throw std::runtime_error("unstable branch failure");
    auto reduced = depth ? BranchPairReducer(leaves[0],leaves[1],depth,trial).run()
                         : shrink_siblings(leaves,trial);
    if (!trial(reduced,"final",false,false)) throw std::runtime_error("branch failure did not reproduce");
    return true;
}
} // namespace detail
