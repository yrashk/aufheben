#pragma once
#include "../core.h"

namespace hegel::generators {
using RecursiveParams = aufheben_cpp::generators::RecursiveParams;

namespace detail {
// Convert handles without introducing an extra draw span. The native
// recursive generator owns the lifetime of each depth-specific child.
template<class T>
aufheben_cpp::Labeled<T> native_handle(AnyGenerator<T> gen) {
    return {std::to_string(gen.label()), [gen](aufheben_cpp::TestCase& state) {
        return gen.do_draw(TestCase(state));
    }};
}

template<class T>
class RecursiveHandle final : public ValuePrinted<T> {
    aufheben_cpp::Labeled<T> gen_;
public:
    explicit RecursiveHandle(aufheben_cpp::Labeled<T> gen) : gen_(std::move(gen)) {}
    uint64_t label() const override { return internal::label(internal::LabelName::Recursive); }
    T do_draw(const TestCase& tc) const override { return gen_.generate(tc.state()); }
};
}

template<class T, class F>
Generator<T> recursive(AnyGenerator<T> leaf, F branch, RecursiveParams params={}) {
    auto tree = aufheben_cpp::generators::recursive(detail::native_handle(leaf),
        [branch](aufheben_cpp::Labeled<T> child) {
            Generator<T> handle(new detail::RecursiveHandle<T>(std::move(child)));
            return detail::native_handle<T>(std::invoke(branch,handle));
        }, params);
    return new detail::RecursiveHandle<T>(std::move(tree));
}
}
