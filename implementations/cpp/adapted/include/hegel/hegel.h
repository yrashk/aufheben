#pragma once
#define HEGEL_HAS_REFLECTION 0
#include "core.h"
#include "generators/numeric.h"
#include "generators/collections.h"
#include "generators/primitives.h"
#include "generators/combinators.h"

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
