#pragma once
// Included inside hegel after TestCase.
namespace generators {
template<class T> auto just(T value) {
    return Labeled<T>{"constant",[value=std::move(value)](TestCase&){ return value; }};
}
template<class... G> auto tuples(G... fields) {
    using T = std::tuple<decltype(std::declval<TestCase&>().draw(fields))...>;
    return Labeled<T>{"tuple:"+std::to_string(sizeof...(G)),[fields...](TestCase& tc) {
        // List initialization sequences draws from left to right.
        return T{tc.draw(fields)...};
    }};
}
template<class G> auto one_of(std::vector<G> options) {
    if (options.empty()) throw std::invalid_argument("empty branch list");
    using T = decltype(std::declval<TestCase&>().draw(options.front()));
    return Labeled<T>{"branch",[options=std::move(options)](TestCase& tc) {
        auto i = tc.draw(integers<size_t>({0,options.size()-1}));
        return tc.draw(options.at(i));
    }};
}
template<class G> auto one_of(std::initializer_list<G> options) {
    return one_of(std::vector<G>(options));
}
}
