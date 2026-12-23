#pragma once
// These two frontends expose the same namespace. Isolate the engine's
// existing facade inside this translation unit, then restore the public name.
#define hegel aufheben_cpp
#include "../../../include/hegel/hegel.h"
#undef hegel

namespace hegel {
class Printer;
namespace generators {
template<class T> class AnyGenerator;
template<class T> class Generator;
}

class TestCase {
    aufheben_cpp::TestCase& state_;
public:
    explicit TestCase(aufheben_cpp::TestCase& state) : state_(state) {}
    TestCase(const TestCase&) = delete;
    TestCase& operator=(const TestCase&) = delete;
    std::vector<size_t> draw_counted(size_t maximum, bool sized = false) const {
        return state_.draw_counted(maximum,sized);
    }
    TestCase branch() const { return TestCase(state_.branch()); }
    void disable_branch_shrinking() const { state_.disable_branch_shrinking(); }
    void assume(bool valid) const { state_.assume(valid); }
    [[noreturn]] void reject() const { throw aufheben_cpp::detail::Rejected{}; }
    aufheben_cpp::TestCase& state() const { return state_; }

    template<class F> auto span(uint64_t label, F body) const {
        return state_.span(std::to_string(label), std::move(body));
    }
    template<class T> T draw(const generators::Generator<T>& gen) const {
        return draw_silent(gen);
    }
    template<class T> T draw(std::string_view, const generators::Generator<T>& gen) const {
        return draw(gen);
    }
    template<class T> T draw_silent(const generators::AnyGenerator<T>& gen) const {
        return span(gen.label(), [&] { return gen.do_draw(*this); });
    }
    template<class T> T draw_and_print(const generators::Generator<T>& gen, Printer& printer) const {
        return span(gen.label(), [&] { return gen.do_draw_and_print(*this, printer); });
    }
};
}
