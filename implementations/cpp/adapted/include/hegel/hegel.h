#pragma once
#define HEGEL_HAS_REFLECTION 0
#include "core.h"
#include "generators/numeric.h"
#include "generators/collections.h"
#include "generators/primitives.h"
#include "generators/combinators.h"
#include "generators/recursive.h"
#include "generators/values.h"

namespace hegel {
using Settings = aufheben_cpp::Settings;
using HealthCheck = aufheben_cpp::HealthCheck;
inline void test(const std::function<void(TestCase&)>& body, const Settings& settings = {},
                 const std::vector<std::string>& failure_blobs = {}) {
    aufheben_cpp::test([&](aufheben_cpp::TestCase& state) {
        TestCase tc(state);
        body(tc);
    }, settings, failure_blobs);
}

namespace generators {
    // Finite keys are drawn by position, without replacement. The
    // existing maps(Generator, Generator) overload retains retry semantics.
    template<class K, class V>
    class FiniteMapsGenerator : public detail::ValuePrinted<std::map<K,V>> {
        std::vector<K> keys_;
        Generator<V> values_;
        size_t low_, high_;
    public:
        FiniteMapsGenerator(std::vector<K> keys, Generator<V> values, MapsParams sizes)
            : keys_(std::move(keys)), values_(std::move(values)), low_(sizes.min_size),
              high_(std::min(keys_.size(), sizes.max_size.value_or(keys_.size()))) {
            if (low_ > high_) throw std::invalid_argument("impossible map size");
            if (std::set<K>(keys_.begin(), keys_.end()).size() != keys_.size())
                throw std::invalid_argument("duplicate finite key");
        }
        std::map<K,V> do_draw(const TestCase& tc) const override {
            internal::CollectionHandle count(tc, low_, high_);
            auto remaining = keys_;
            std::map<K,V> result;
            while (!remaining.empty() && count.more(tc)) {
                const auto index = internal::draw_integer(tc, 0, static_cast<int64_t>(remaining.size()-1));
                result.emplace(remaining[index], tc.draw_silent(values_));
                remaining.erase(remaining.begin()+index);
            }
            return result;
        }
        uint64_t label() const override {
            return internal::combine_labels({internal::label(internal::LabelName::Dicts), values_.label()});
        }
    };

    template<class K, class V>
    Generator<std::map<K,V>> maps(std::vector<K> keys, Generator<V> values, MapsParams sizes = {}) {
        return Generator<std::map<K,V>>(new FiniteMapsGenerator<K,V>(
            std::move(keys), std::move(values), sizes));
    }

    // Aufheben extension. The original integers<T> requires a built-in integral type.
    class BigIntegersGenerator : public detail::ValuePrinted<mpz_class> {
        mpz_class lo_, hi_;
    public:
        BigIntegersGenerator(mpz_class lo, mpz_class hi) : lo_(lo), hi_(hi) {
            if (lo > hi) throw std::invalid_argument("empty integer interval");
        }
        mpz_class do_draw(const TestCase& tc) const override {
            return tc.state().big_integer(lo_,hi_);
        }
        uint64_t label() const override {
            return internal::label(internal::LabelName::Integers);
        }
    };
    inline Generator<mpz_class> big_integers(mpz_class lo, mpz_class hi) {
        return Generator<mpz_class>(new BigIntegersGenerator(lo,hi));
    }

        class BooleansGenerator : public detail::ValuePrinted<bool> {
          public:
            explicit BooleansGenerator(double p) : p_(p) {}

            bool do_draw(const TestCase& tc) const override {
                return internal::draw_boolean(tc, p_);
            }

            uint64_t label() const override {
                return internal::label(internal::LabelName::Booleans);
            }

          private:
            double p_;
        };
    inline Generator<bool> booleans() {
        return Generator<bool>(new BooleansGenerator(0.5));
    }

    inline Generator<bool> weighted_booleans(double p) {
        if (!(p >= 0.0 && p <= 1.0)) {
            throw std::invalid_argument(
                "weighted_booleans: p must be between 0 and 1, got " +
                std::to_string(p));
        }
        return Generator<bool>(new BooleansGenerator(p));
    }
} }
