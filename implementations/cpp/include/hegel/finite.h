#pragma once
// Included by hegel.h in namespace hegel after the scalar generators.
namespace generators {
struct SubsequencesParams {
    size_t min_size = 0;
    std::optional<size_t> max_size = {};
};
struct SamplesParams {
    size_t min_size = 0;
    std::optional<size_t> max_size = {};
    bool replacement = true;
};
template<class T> struct Population {
    std::vector<T> values;
    size_t low, high;
    bool ordered, replacement;
    template<class F> auto map(F f) const {
        return Mapped<Population,F>{*this,std::move(f)};
    }
};
template<class T> auto samples(std::vector<T> xs, SamplesParams p = {}) {
    auto high = p.max_size.value_or(std::numeric_limits<size_t>::max());
    if (!p.replacement || xs.empty()) high = std::min(high,xs.size());
    if (p.min_size > high) throw std::invalid_argument("infeasible sample size");
    return Population<T>{std::move(xs),p.min_size,high,false,p.replacement};
}
template<class T> auto permutations(std::vector<T> xs) {
    auto n = xs.size();
    return samples(std::move(xs),{n,n,false});
}
template<class T> auto subsequences(std::vector<T> xs, SubsequencesParams p = {}) {
    auto g = samples(std::move(xs),{p.min_size,p.max_size,false});
    g.ordered = true;
    return g;
}
template<class T> auto sampled_from(std::vector<T> xs) {
    if (xs.empty()) throw std::invalid_argument("empty population");
    auto index = integers<size_t>({0,xs.size()-1});
    return index.map([xs=std::move(xs)](size_t i)->T { return xs.at(i); });
}
template<class T> auto sampled_from(std::initializer_list<T> xs) {
    return sampled_from(std::vector<T>(xs));
}
inline auto sampled_from(std::initializer_list<const char*> xs) {
    return sampled_from(std::vector<std::string>(xs.begin(),xs.end()));
}
template<class T> auto permutations(std::initializer_list<T> xs) {
    return permutations(std::vector<T>(xs));
}
template<class T> auto subsequences(std::initializer_list<T> xs, SubsequencesParams p = {}) {
    return subsequences(std::vector<T>(xs),p);
}
template<class T> auto samples(std::initializer_list<T> xs, SamplesParams p = {}) {
    return samples(std::vector<T>(xs),p);
}
}
