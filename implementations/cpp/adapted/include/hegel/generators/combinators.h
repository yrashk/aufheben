#pragma once

#include <cstdint>
#include <functional>
#include <initializer_list>
#include <memory>
#include <optional>
#include <stdexcept>
#include <string>
#include <tuple>
#include <variant>
#include <vector>

#include "hegel/core.h"

namespace hegel::generators {

    /// @cond INTERNAL
    // Concrete IGenerator for sampled_from(). Draws an index into the
    // captured `elements_` vector and returns that element.
    template <typename T>
    class SampledFromGenerator
        : public detail::value_base_t<T, is_representable_v<T>> {
      public:
        explicit SampledFromGenerator(std::vector<T> elements)
            : elements_(std::move(elements)) {
            if (elements_.empty()) {
                throw std::invalid_argument(
                    "sampled_from requires a non-empty vector");
            }
        }

        T do_draw(const TestCase& tc) const override {
            int64_t index = hegel::internal::draw_integer(
                tc, 0, static_cast<int64_t>(elements_.size() - 1));
            return elements_[static_cast<size_t>(index)];
        }

        uint64_t label() const override {
            return hegel::internal::label(
                hegel::internal::LabelName::SampledFrom);
        }

      private:
        std::vector<T> elements_;
    };

    // Concrete IGenerator for one_of(). Draws a branch index inside a
    // one_of span, then delegates to that branch.
    template <typename T, bool Printable>
    class OneOfGenerator : public detail::Structural<T, Printable> {
      public:
        explicit OneOfGenerator(
            std::vector<detail::handle_t<Printable, T>> gens)
            : gens_(std::move(gens)) {
            if (gens_.empty()) {
                throw std::invalid_argument(
                    "one_of requires a non-empty vector of generators");
            }
            std::vector<uint64_t> branches;
            branches.reserve(gens_.size());
            for (const auto& gen : gens_) {
                branches.push_back(gen.label());
            }
            namespace hi = hegel::internal;
            label_ = hi::combine_labels({hi::label(hi::LabelName::OneOf),
                                         hi::combine_labels(branches)});
        }

        uint64_t label() const override { return label_; }

      protected:
        T draw_printing(const TestCase& tc, Printer& printer) const override {
            namespace hi = hegel::internal;
            int64_t index =
                hi::draw_integer(tc, 0, static_cast<int64_t>(gens_.size() - 1));
            return detail::draw_component(tc, gens_[static_cast<size_t>(index)],
                                          printer);
        }

      private:
        std::vector<detail::handle_t<Printable, T>> gens_;
        uint64_t label_;
    };
    /// @endcond

    /// @name Misc
    /// @{

    /**
     * @brief Sample from a fixed set of values.
     *
     * @code{.cpp}
     * auto color = sampled_from({"red", "green", "blue"});
     * auto digit = sampled_from({1, 2, 3, 4, 5});
     * @endcode
     *
     * The result prints the chosen value by its C++ representation, so it
     * is printable when hegel::is_representable_v is true for T.
     *
     * @tparam T Element type
     * @param elements Vector of values to sample from (must not be empty)
     * @return Generator that picks from elements
     */
    template <typename T> auto sampled_from(const std::vector<T>& elements) {
        return detail::handle_t<is_representable_v<T>, T>(
            std::make_shared<SampledFromGenerator<T>>(elements));
    }

    /**
     * @brief Sample from a fixed set of values (initializer list).
     * @tparam T Element type
     * @param elements Values to sample from (must not be empty)
     * @return Generator that picks from elements
     */
    template <typename T> auto sampled_from(std::initializer_list<T> elements) {
        return sampled_from(std::vector<T>(elements));
    }

    /**
     * @brief Sample from a fixed set of C-string literals.
     * @param elements String literals to sample from (must not be empty)
     * @return Generator of std::string picking from elements
     */
    inline Generator<std::string>
    sampled_from(std::initializer_list<const char*> elements) {
        std::vector<std::string> strings;
        strings.reserve(elements.size());
        for (const char* s : elements) {
            strings.push_back(s);
        }
        return sampled_from(strings);
    }

    /// @}

    /// @name Combinators
    /// @{

    /**
     * @brief Choose from multiple generators of the same type.
     *
     * Randomly selects one generator and uses it to produce a value. The
     * value prints as the chosen generator prints it, so the result is
     * printable when every generator is.
     *
     * @code{.cpp}
     * auto range = one_of({
     *     integers<int>({.min_value = 0, .max_value = 10}),
     *     integers<int>({.min_value = 100, .max_value = 110})
     * });
     * @endcode
     *
     * @tparam T Value type (all generators must produce this type)
     * @param gens Vector of generators to choose from (must not be empty)
     * @return Generator that delegates to a randomly chosen generator
     */
    template <typename T> Generator<T> one_of(std::vector<Generator<T>> gens) {
        return Generator<T>(new OneOfGenerator<T, true>(std::move(gens)));
    }

    /**
     * @brief Choose from generators that are not all printable.
     *
     * A braced list of generators that are not all printable, such as
     * `one_of<int>({printable, silent})`, converts to this overload.
     *
     * @tparam T Value type (all generators must produce this type)
     * @param gens Vector of generators to choose from (must not be empty)
     * @return AnyGenerator that delegates to a randomly chosen generator
     */
    template <typename T>
    AnyGenerator<T> one_of(std::vector<AnyGenerator<T>> gens) {
        return AnyGenerator<T>(new OneOfGenerator<T, false>(std::move(gens)));
    }

    /**
     * @brief Choose from a list of printable generators (initializer list).
     * @tparam T Value type produced by each generator
     * @param gens Generators to choose from (must not be empty)
     * @return Generator that picks from gens and forwards do_draw
     */
    template <typename T>
    Generator<T> one_of(std::initializer_list<Generator<T>> gens) {
        return one_of(std::vector<Generator<T>>(gens));
    }

    /// @cond INTERNAL
    namespace detail {

        template <typename Variant, typename GenTuple, size_t I = 0>
        Variant draw_variant_impl(const GenTuple& gens, size_t idx,
                                  const TestCase& tc, Printer& printer) {
            if constexpr (I + 1 < std::tuple_size_v<GenTuple>) {
                if (idx != I) {
                    return draw_variant_impl<Variant, GenTuple, I + 1>(
                        gens, idx, tc, printer);
                }
            }
            return Variant{std::in_place_index<I>,
                           draw_component(tc, std::get<I>(gens), printer)};
        }

    } // namespace detail

    // Concrete IGenerator for variant(). Draws a branch index inside a
    // one_of span; branches can have heterogeneous types.
    template <bool Printable, typename... Ts>
    class VariantGenerator
        : public detail::Structural<std::variant<Ts...>, Printable> {
      public:
        using Result = std::variant<Ts...>;

        explicit VariantGenerator(detail::handle_t<Printable, Ts>... gens)
            : gens_(std::move(gens)...) {
            namespace hi = hegel::internal;
            std::vector<uint64_t> branches = std::apply(
                [](const auto&... g) {
                    return std::vector<uint64_t>{g.label()...};
                },
                gens_);
            label_ = hi::combine_labels({hi::label(hi::LabelName::OneOf),
                                         hi::combine_labels(branches)});
        }

        uint64_t label() const override { return label_; }

      protected:
        Result draw_printing(const TestCase& tc,
                             Printer& printer) const override {
            namespace hi = hegel::internal;
            constexpr size_t N = sizeof...(Ts);
            int64_t index =
                hi::draw_integer(tc, 0, static_cast<int64_t>(N - 1));
            printer.begin_block(detail::open_text<Result>(printer, "{"));
            if (printer.should_print()) {
                printer.text("std::in_place_index<" + std::to_string(index) +
                             ">");
            }
            printer.separator();
            Result result = detail::draw_variant_impl<Result, decltype(gens_)>(
                gens_, static_cast<size_t>(index), tc, printer);
            printer.end_block("}");
            return result;
        }

      private:
        std::tuple<detail::handle_t<Printable, Ts>...> gens_;
        uint64_t label_;
    };

    // Concrete IGenerator for optional(). A boolean draw inside an
    // optional span gates presence; false shrinks toward nullopt.
    template <typename T, bool Printable>
    class OptionalGenerator
        : public detail::Structural<std::optional<T>, Printable> {
      public:
        explicit OptionalGenerator(detail::handle_t<Printable, T> gen)
            : gen_(std::move(gen)),
              label_(hegel::internal::combine_labels(
                  {hegel::internal::label(hegel::internal::LabelName::Optional),
                   gen_.label()})) {}

        uint64_t label() const override { return label_; }

      protected:
        std::optional<T> draw_printing(const TestCase& tc,
                                       Printer& printer) const override {
            namespace hi = hegel::internal;
            std::optional<T> result;
            if (hi::draw_boolean(tc, 0.5)) {
                printer.begin_block(
                    detail::open_text<std::optional<T>>(printer, "{"));
                result = detail::draw_component(tc, gen_, printer);
                printer.end_block("}");
            } else {
                printer.text(
                    detail::open_text<std::optional<T>>(printer, "{}"));
            }
            return result;
        }

      private:
        detail::handle_t<Printable, T> gen_;
        uint64_t label_;
    };
    /// @endcond

    /**
     * @brief Generate std::variant from heterogeneous generators.
     *
     * Each generator produces one possible variant alternative. The
     * variant prints the alternative as its generator prints it, so it is
     * printable when every generator is.
     *
     * @code{.cpp}
     * auto value = variant(integers<int>(), text(), booleans());
     * // Returns std::variant<int, std::string, bool>
     * @endcode
     *
     * @tparam Ts Variant alternative types
     * @param gens Generators for each alternative
     * @return Generator producing variant
     */
    template <typename... Ts>
    Generator<std::variant<Ts...>> variant(Generator<Ts>... gens) {
        return Generator<std::variant<Ts...>>(
            new VariantGenerator<true, Ts...>(std::move(gens)...));
    }

    /**
     * @brief Generate std::variant from generators that are not all
     *        printable.
     *
     * @tparam Ts Variant alternative types
     * @param gens Generators for each alternative
     * @return AnyGenerator producing variant
     */
    template <typename... Ts>
    AnyGenerator<std::variant<Ts...>> variant(AnyGenerator<Ts>... gens) {
        return AnyGenerator<std::variant<Ts...>>(
            new VariantGenerator<false, Ts...>(std::move(gens)...));
    }

    /**
     * @brief Generate optional values (present or absent).
     *
     * Randomly produces either a value from the given generator or
     * std::nullopt. It is printable when @p gen is.
     *
     * @code{.cpp}
     * auto maybe_int = optional(integers<int>());
     * // Returns std::optional<int>, may be nullopt
     * @endcode
     *
     * @tparam T Value type
     * @param gen Generator for the value when present
     * @return Generator producing optional values
     */
    template <typename T>
    Generator<std::optional<T>> optional(Generator<T> gen) {
        return Generator<std::optional<T>>(
            new OptionalGenerator<T, true>(std::move(gen)));
    }

    /**
     * @brief Generate optional values from a generator that is not
     *        printable.
     *
     * @tparam T Value type
     * @param gen Generator for the value when present
     * @return AnyGenerator producing optional values
     */
    template <typename T>
    AnyGenerator<std::optional<T>> optional(AnyGenerator<T> gen) {
        return AnyGenerator<std::optional<T>>(
            new OptionalGenerator<T, false>(std::move(gen)));
    }

    /// @}

    /// @cond INTERNAL
    // Generator that delegates to an implementation supplied later through a
    // shared slot. Handed out by DeferredGeneratorDefinition::generator().
    template <typename T, bool Printable>
    class DeferredGenerator : public detail::Structural<T, Printable> {
      public:
        using Slot = std::optional<detail::handle_t<Printable, T>>;

        explicit DeferredGenerator(std::shared_ptr<Slot> slot)
            : slot_(std::move(slot)) {}

        uint64_t label() const override {
            return hegel::internal::label(hegel::internal::LabelName::Deferred);
        }

      protected:
        T draw_printing(const TestCase& tc, Printer& printer) const override {
            if (!*slot_) {
                throw std::runtime_error(
                    "deferred generator drawn before set() was called");
            }
            return detail::draw_component(tc, **slot_, printer);
        }

      private:
        std::shared_ptr<Slot> slot_;
    };
    /// @endcond

    /**
     * @brief A forward reference to a generator whose definition is provided
     *        later.
     *
     * Created by deferred() or deferred_silent(). Call generator() to obtain
     * handles that can be embedded in other generators before the
     * implementation is known, then call set() to install it. This enables
     * self-recursive and mutually recursive generators.
     *
     * @tparam T Value type produced by the eventual generator.
     * @tparam Printable Whether the generator is printable: true for
     *   deferred(), false for deferred_silent().
     */
    template <typename T, bool Printable = true>
    class DeferredGeneratorDefinition {
      public:
        /// The handle type of the generator.
        using Handle = detail::handle_t<Printable, T>;

        DeferredGeneratorDefinition()
            : slot_(std::make_shared<
                    typename DeferredGenerator<T, Printable>::Slot>()) {}

        /**
         * @brief Return a handle that delegates to whatever is later passed to
         *        set(). May be called multiple times. Drawing from it before
         * set() is called throws.
         *
         * The handle prints what the installed generator prints.
         *
         * @return A Generator (an AnyGenerator for deferred_silent()) that
         *   delegates to the implementation installed by set().
         */
        Handle generator() const {
            return Handle(
                std::make_shared<DeferredGenerator<T, Printable>>(slot_));
        }

        /**
         * @brief Set the implementation for this deferred generator.
         *
         * All handles previously returned by generator() delegate to @p gen.
         * May be called only once. A second call throws. Drawing from a handle
         * before set() is called throws.
         *
         * @param gen The generator to install as the implementation.
         */
        void set(Handle gen) {
            if (*slot_) {
                throw std::runtime_error(
                    "deferred generator set() called more than once");
            }
            *slot_ = std::move(gen);
        }

      private:
        std::shared_ptr<typename DeferredGenerator<T, Printable>::Slot> slot_;
    };

    /**
     * @brief Create a deferred generator definition for forward references.
     *
     * The generator is printable: set() takes a Generator\<T\>. For a
     * definition that is not printable, use deferred_silent().
     *
     * @tparam T Value type produced by the eventual generator.
     * @return A DeferredGeneratorDefinition whose generator() handles can be
     *   used before set() supplies the implementation.
     *
     * @code{.cpp}
     * struct Tree { int leaf; std::vector<Tree> children; };
     * auto tree = gs::deferred<Tree>();
     * auto leaf = gs::integers<int>().map([](int v) { return Tree{v, {}}; });
     * auto branch = gs::compose([tree](const hegel::TestCase& tc) {
     *     return Tree{0, {tc.draw(tree.generator()),
     * tc.draw(tree.generator())}};
     * });
     * tree.set(gs::one_of<Tree>({leaf, branch}));
     * @endcode
     */
    template <typename T> DeferredGeneratorDefinition<T, true> deferred() {
        return DeferredGeneratorDefinition<T, true>();
    }

    /**
     * @brief Create a deferred generator definition that is not printable.
     *
     * As deferred(), but generator() returns an AnyGenerator\<T\> and set()
     * takes one.
     *
     * @tparam T Value type produced by the eventual generator.
     * @return A DeferredGeneratorDefinition whose generator() handles can be
     *   used before set() supplies the implementation.
     */
    template <typename T>
    DeferredGeneratorDefinition<T, false> deferred_silent() {
        return DeferredGeneratorDefinition<T, false>();
    }
} // namespace hegel::generators
