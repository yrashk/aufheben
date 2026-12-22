#pragma once
#include "shrink.h"
#include <functional>

namespace hegel::detail {
// Fixed pair or variable-length vector of nonnegative integers with
// lower bound zero. All proposals run through the original property.
using Values = std::vector<Wide>;
inline Tape vector_tape(const Values& xs, bool fixed = false) {
    if (fixed) return Tape(xs.begin(),xs.end());
    Tape result;
    for (Wide x : xs) {
        result.emplace_back(true);
        result.emplace_back(x);
    }
    result.emplace_back(false);
    return result;
}

template<class Random>
class VectorReducer {
    Values best, checkpoint;
    size_t improvements = 0;
    Wide hi;
    size_t minimum, maximum;
    std::vector<Tape> partials;
    double probability;
    Random& rng;
    std::function<bool(const Tape&,bool,bool)> evaluate;
    std::map<Values,bool> seen;
    std::set<size_t> changed;

    bool attempt(Values xs, Mode mode = Mode::reduce) {
        if (improvements >= 500 || xs.size() < minimum) return false;
        bool better = xs.size() < best.size() || (xs.size() == best.size() && xs < best);
        if (!better && mode == Mode::reduce) return false;
        bool eligible = better && mode != Mode::inspect;
        auto [it,fresh] = seen.try_emplace(xs,false);
        if (fresh || mode == Mode::continuation) {
            if (mode == Mode::probe) rng.spawn();
            it->second = evaluate(vector_tape(xs,minimum==maximum),eligible,false);
        }
        if (!eligible || !it->second) return false;
        ++improvements;
        best = std::move(xs);
        if (best.size() != checkpoint.size()) changed.clear();
        else for (size_t i = 0; i < best.size(); ++i)
            if (best[i] != checkpoint[i]) changed.insert(i);
        return true;
    }

    bool replace(size_t i, Wide x, Mode mode = Mode::reduce) {
        if (best[i] == x) return true;
        if (x < 0 || x > hi) return false;
        auto xs = best;
        xs[i] = x;
        return attempt(std::move(xs),mode);
    }

    void offset() {
        std::vector<size_t> active;
        Wide limit = hi;
        for (auto i : changed) if (best[i] > 0) {
            limit = std::min(limit,best[i]);
            active.push_back(i);
        }
        if (active.size() < 2) return;
        auto base = best;
        search([&](Wide k) {
            if (k > limit) return false;
            auto xs = base;
            for (auto i : active) xs[i] -= k;
            return attempt(std::move(xs));
        });
        changed.clear();
        checkpoint = best;
    }

    void binary() {
        Values before;
        do {
            before = best;
            for (size_t i = 0; i < best.size(); ++i)
                minimize([&] { return best[i]; }, [&](Wide x) {
                    if (!replace(i,x)) return false;
                    offset();
                    return true;
                });
        } while (best != before);
    }

    void group(const std::vector<size_t>& indices) {
        auto lower = [&](Wide v) {
            if (v < 0) return false;
            auto xs = best;
            for (auto i : indices) xs[i] = v;
            return attempt(std::move(xs));
        };
        lower(0);
        Wide base = best[indices.front()];
        search([&](Wide k) { return k < 128 && lower(base >> k); });
        for (int step : {2,1})
            search([&](Wide k) { return lower(best[indices.front()]-step*k); });
    }

    void erase_spans() {
        Values old;
        do {
            old = best;
            size_t previous = best.size();
            for (size_t k = 0; k < 2*best.size(); ++k) {
                auto xs = best;
                xs.erase(xs.begin()+k/2);
                if (xs.size() >= minimum) attempt(std::move(xs));
                else if (previous != k/2) {
                    previous = k/2;
                    raw(vector_tape(xs));
                }
            }
        } while (old != best);
    }

    void duplicates() {
        Values old;
        if (best.size() < 2) return;
        attempt({});
        do {
            old = best;
            std::set<Wide> visited;
            for (Wide x : old) {
                if (!x || !visited.insert(x).second) continue;
                std::vector<size_t> indices;
                for (size_t i = 0; i < old.size(); ++i) if (old[i] == x) indices.push_back(i);
                if (indices.size() < 2) continue;
                group(indices);
                if (indices.size() < 3 || indices.size() > 8) continue;
                for (auto skip : indices) {
                    if (std::any_of(indices.begin(),indices.end(),[&](auto i) { return best[i] != x; })) break;
                    auto rest = indices;
                    std::erase(rest,skip);
                    group(rest);
                }
            }
        } while (old != best);
    }

    static Wide numeric(const Tape::value_type& node) {
        if (auto flag = std::get_if<bool>(&node)) return *flag;
        return std::get<Wide>(node);
    }

    // Cutting a tape can move an integer into a continuation slot, or
    // exhaust the prefix before the callback has obtained its value.
    void raw(const Tape& edited) {
        Values xs;
        for (size_t i = 0; i < edited.size(); ++i) {
            Wide x = numeric(edited[i]);
            if (i%2) xs.push_back(x);
            else if (!x && xs.size() >= minimum) { attempt(std::move(xs)); return; }
        }
        auto partial = vector_tape(xs);
        partial.pop_back();
        if (edited.size()%2) partial.emplace_back(true);
        for (auto& entry : seen) {
            auto full = vector_tape(entry.first);
            if (full.size() >= partial.size() && std::equal(partial.begin(),partial.end(),full.begin()))
                return;
        }
        for (const auto& path : partials)
            if (path.size() > partial.size() && std::equal(partial.begin(),partial.end(),path.begin()))
                return;
        if (std::find(partials.begin(),partials.end(),partial) == partials.end())
            partials.push_back(partial);
        evaluate(partial,false,true);
    }

    // Continuations and integers alternate. The starting parity keeps
    // true and 1 distinct when matching windows by value. Compare forced
    // markers only after locating the preceding occurrence of a window.
    void repeat_cuts(const Tape& tape) {
        auto forced = [&](size_t i) {
            return i%2 == 0 && (i/2 < minimum || i/2 == maximum);
        };
        std::set<std::pair<size_t,size_t>> cuts;
        for (size_t width = 4; width; --width) {
            std::map<std::pair<size_t,Values>,size_t> last;
            for (size_t i = 0; i+width <= tape.size(); ++i) {
                Values window;
                for (size_t k = 0; k < width; ++k) window.push_back(numeric(tape[i+k]));
                auto [it,fresh] = last.try_emplace(std::make_pair(i%2,std::move(window)),i);
                if (fresh) continue;
                size_t prev = it->second;
                it->second = i;
                bool same = true;
                for (size_t k = 0; k < width; ++k) same &= forced(prev+k) == forced(i+k);
                if (same) cuts.emplace(prev,i);
            }
        }
        // Different cuts can leave the same interrupted prefix.
        for (auto it = cuts.rbegin(); it != cuts.rend(); ++it) {
            auto [start,stop] = *it;
            auto current = vector_tape(best);
            if (stop > current.size()) continue;
            current.erase(current.begin()+start,current.begin()+stop);
            raw(current);
        }
    }

    void chunks() {
        auto tape = vector_tape(best);
        size_t n = tape.size();
        auto cut = [&](size_t i, size_t k) {
            auto shorter = tape;
            shorter.erase(shorter.begin()+i,shorter.begin()+i+k);
            raw(shorter);
            return shorter;
        };
        for (size_t k : {5,4,3,2,1})
            for (size_t i = 0; i+k <= n; ++i) cut(i,k);
        for (size_t k = std::min<size_t>(8,n-1); k; --k)
            for (size_t i = n-k; i-- > 0;) {
                auto shorter = cut(i,k);
                if (!i) continue;
                auto& prev = shorter[i-1];
                if (auto b = std::get_if<bool>(&prev)) {
                    if (!*b) continue;
                    *b = false;
                } else {
                    auto& x = std::get<Wide>(prev);
                    if (!x) continue;
                    --x;
                }
                raw(shorter);
            }
        repeat_cuts(tape);
        tape = vector_tape(best);
        for (size_t k = tape.size(); k; k /= 2) {
            for (size_t i = 0; i+k <= tape.size();) {
                if (!numeric(tape[i])) { ++i; continue; }
                auto zeroed = tape;
                for (size_t j = i; j < i+k; ++j) {
                    if (j%2) zeroed[j] = Wide(0);
                    else zeroed[j] = false;
                }
                bool forced = i+k == tape.size() && best.size() == maximum;
                for (size_t j = 0; j < minimum; ++j) forced |= i <= 2*j && 2*j < i+k;
                if (!forced) raw(zeroed);
                i += k;
            }
        }
    }

    void coordinated() {
        size_t n = best.size();
        auto two = [&](size_t i, Wide x, size_t j, Wide y) {
            auto xs = best;
            xs[i] = x;
            xs[j] = y;
            return attempt(std::move(xs));
        };
        // Integer passes count positions without continuation bits.
        for (;;) {
            auto start = best;
            for (size_t gap = 1; gap < n && gap < 8; ++gap)
                for (size_t i = n-gap; i-- > 0;) {
                    size_t j = i+gap;
                    Wide total = best[i]+best[j], left = 0, right = best[i];
                    if (total <= hi && two(i,0,j,total)) continue;
                    while (right-left > 1) {
                        Wide mid = (left+right)/2;
                        if (total-mid <= hi && two(i,mid,j,total-mid)) right = mid;
                        else left = mid;
                    }
                }
            if (best == start) break;
        }
        for (size_t i = 0; i < n; ++i)
            for (size_t j = i+1; j < n && j <= i+3; ++j) {
                Wide x = best[i], y = best[j];
                search([&](Wide k) { return k <= std::min(x,y) && two(i,x-k,j,y-k); });
            }
        // Lower-and-bump counts tape slots, including continuation bits.
        auto extend = [&](const Values& xs) {
            auto prefix = vector_tape(xs);
            prefix.back() = true;
            for (int k = 0; k < 3; ++k) raw(prefix);
        };
        if (n < maximum && attempt(Values(best.begin(),best.end()-1))) return;
        for (int gap : {1,2,3}) {
            if (minimum == maximum && gap != 2) continue;
            for (size_t i = 0; i < n; ++i) {
                if (gap == 1 && attempt(Values(best.begin(),best.begin()+i))) return;
                Wide a = best[i];
                if (!a) continue;
                for (Wide v : std::set<Wide>{0,a-1}) {
                    auto xs = best;
                    xs[i] = v;
                    if (gap == 1) {
                        attempt(xs);
                        xs.resize(i+1);
                        if (attempt(xs) && best.size() < n) return;
                        if (i+1 == n && n < maximum) extend(xs);
                    } else if (gap == 2 && i+1 < n) {
                        Wide b = best[i+1];
                        if (minimum == maximum) two(i,v,i+1,b);
                        bool improved = false;
                        for (int k : {1,2,4})
                            if (b+k <= hi && two(i,v,i+1,b+k)) {
                                improved = true;
                                break;
                            }
                        if (improved) continue;
                        for (Wide k = 1; k <= 128 && k <= hi; k *= 2) {
                            two(i,v,i+1,k-1);
                            two(i,v,i+1,k);
                        }
                        two(i,v,i+1,hi);
                    } else if (gap == 3 && i+1 < n) {
                        if (i+2 < n) {
                            xs.resize(i+2);
                            if (attempt(xs)) return;
                        } else if (n < maximum) extend(xs);
                    }
                }
            }
        }
    }

    void redistribute() {
        Wide total = 0;
        for (auto x : best) total += x;
        if (best.size() >= 2 && total > hi) return coordinated();
        if (best.size() > 1) {
            Values old;
            do {
                old = best;
                for (size_t gap = 1; gap < 8 && gap < best.size(); ++gap)
                    for (size_t j = best.size()-1; j >= gap; --j) {
                        auto xs = best;
                        xs[j] += xs[j-gap];
                        xs[j-gap] = 0;
                        attempt(std::move(xs));
                    }
            } while (best != old);
            if (best.size() < maximum) attempt(Values(best.begin(),best.end()-1));
        }
        for (size_t k = 1; k < best.size(); ++k) attempt(Values(best.begin(),best.begin()+k));
        if (best.empty()) return;
        Wide previous = best.back();
        for (Wide target : {Wide(0),previous-1}) {
            if (target < 0 || best.empty()) continue;
            auto xs = best;
            xs.back() = target;
            attempt(xs);
            if (best.size() < maximum) {
                auto prefix = vector_tape(xs);
                prefix.back() = true;
                for (int i = 0; i < 3; ++i) raw(prefix);
            }
            if (previous == 1) break;
        }
    }

public:
    VectorReducer(Values initial, Wide high, size_t low, size_t cap, double p, Random& stream,
                  std::function<bool(const Tape&,bool,bool)> callback)
        : best(initial), checkpoint(initial), hi(high), minimum(low), maximum(cap), probability(p),
          rng(stream), evaluate(std::move(callback)), seen{{initial,true}} {}

    Tape run() {
        for (size_t i = 0; i < best.size(); ++i)
            if (best[i] <= 10) replace(i,0,Mode::inspect);
        const bool fixed = minimum == maximum;
        if (fixed) attempt({0,0});
        bool early = false, after_delete = false, groups_first = false;
        for (;;) {
            auto original = best;
            if (early) binary();
            // Preserve the order on ties. Deletion outranks a value change.
            if (fixed) duplicates();
            else if (groups_first) {
                duplicates();
                auto size = best.size();
                erase_spans();
                if (best.size() < size) groups_first = false;
            } else {
                erase_spans();
                auto before_groups = best;
                duplicates();
                groups_first = original.size() == best.size() && before_groups != best;
            }
            if (after_delete) binary();
            if (minimum) attempt(Values(minimum,0));
            for (;;) {
                auto previous = best;
                for (size_t i = 0; i < best.size(); ++i) replace(i,0);
                if (fixed || previous == best) break;
            }
            if (fixed) {
                if (attempt({best[1],best[0]})) {
                    replace(0,0);
                    replace(1,0);
                }
                auto tail = best[1];
                if (improvements < 500 && std::none_of(seen.begin(),seen.end(),[&](const auto& e){ return e.first[0] == tail; }))
                    for (int i=0; i<2; ++i) evaluate({tail},false,true);
            } else if (best.size() > 1) {
                auto sorted = best;
                std::sort(sorted.begin(),sorted.end());
                attempt(std::move(sorted));
                chunks();
            }
            auto before = best;
            if (!early && !after_delete) binary();
            after_delete = minimum > 1 && original.size() > minimum && best.size() == minimum && before != best;
            early = best.size() > 1 && original.size() == best.size() && before != best;
            do {
                before = best;
                for (size_t i = 0; i < best.size(); ++i) {
                    Wide a = 0, b = best[i];
                    while (b-a > 1) {
                        Wide mid = (a+b)/2;
                        if (replace(i,mid)) b = mid;
                        else a = mid;
                    }
                }
            } while (before != best);
            offset();
            if (fixed) coordinated();
            else if (!best.empty()) redistribute();
            for (size_t i = 0; i < best.size(); ++i) {
                replace(i,best[i]+1,Mode::probe);
                replace(i,hi,Mode::probe);
            }
            if (!best.empty() && best.size() < maximum) {
                auto child = rng.spawn();
                auto extended = best;
                // Each integer and its following flag use two of the 16 probe slots.
                for (;;) {
                    extended.push_back(child.integer(0,hi));
                    if (extended.size() == maximum || !child.coin(probability)) {
                        attempt(std::move(extended),Mode::continuation);
                        break;
                    }
                    if (extended.size() == best.size()+8) {
                        auto prefix = vector_tape(extended);
                        prefix.back() = true;
                        evaluate(prefix,false,true);
                        break;
                    }
                }
            }
            for (size_t i = 0; i < best.size(); ++i)
                for (int d = 1; d <= 5; ++d) {
                    replace(i,best[i]+d,Mode::inspect);
                    replace(i,best[i]-d,Mode::inspect);
                }
            if (best == original) return vector_tape(best,fixed);
        }
    }
};
} // namespace hegel::detail
