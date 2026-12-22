# frozen_string_literal: true
# Adapted from meganemura/hegel-ruby cdf4dccd (MIT, see LICENSE.txt).
require "hegel"
require "minitest/autorun"

class NativeGeneratorsTest < Minitest::Test
  include Hegel::Syntax::Methods

  def assert_all_examples(generator)
    Hegel.test(seed: 17, test_cases: 32, verbosity: :quiet) do |tc|
      assert yield(tc.draw(generator))
    end
  end

  def test_booleans_draws_against_the_real_engine
    assert_all_examples(booleans) { |v| [true, false].include?(v) }
  end

  # p = 1.0 always yields true without consuming entropy (hegel.h's own
  # documented contract for hegel_generate_boolean), so this is exact, not
  # probabilistic.
  def test_booleans_p_forces_the_probability_of_true
    assert_all_examples(booleans(p: 1.0)) { |v| v == true }
  end

  def test_booleans_p_out_of_range_raises_at_draw_time
    error = assert_raises(Hegel::Error) do
      Hegel.test(verbosity: :quiet) { |tc| tc.draw(booleans(p: 1.5)) }
    end

    assert_includes error.message, "p must be between"
  end

  # ---- integers ----

  def test_integers_draws_against_the_real_engine
    assert_all_examples(integers) { |v| v.is_a?(Integer) }
  end

  def test_integers_min_value_bounds_the_draw
    assert_all_examples(integers(min_value: 100)) { |v| v >= 100 }
  end

  def test_integers_max_value_bounds_the_draw
    assert_all_examples(integers(max_value: 100)) { |v| v <= 100 }
  end

  def test_integers_min_value_greater_than_max_value_raises_at_draw_time
    error = assert_raises(Hegel::Error) do
      Hegel.test(verbosity: :quiet) { |tc| tc.draw(integers(min_value: 5, max_value: 1)) }
    end

    assert_includes error.message, "max_value < min_value"
  end

  # min_value == max_value is the boundary the < check must not reject: it
  # names an exact value, not an empty range.
  def test_integers_min_value_equals_max_value_returns_that_value
    assert_all_examples(integers(min_value: 5, max_value: 5)) { |v| v == 5 }
  end

  # A bound outside int64_t's range dispatches to hegel_generate_integer_big
  # instead of hegel_generate_integer (see IntegerGenerator#do_draw); the
  # caller-facing integers() surface stays the same either way, so this
  # asserts the same thing test_integers_draws_against_the_real_engine does,
  # just with bounds that force the big path on both ends.
  def test_integers_bounds_outside_the_64_bit_range_draw_via_the_big_path
    assert_all_examples(integers(min_value: -(2**100), max_value: 2**100)) do |v|
      v.between?(-(2**100), 2**100)
    end
  end

  # Only one bound outside int64_t's range (min_value defaults to a value
  # that fits, max_value does not): the shape that used to raise "bounds
  # outside the 64-bit range are not supported yet" (a validation this
  # milestone removes; see IntegerGenerator#do_draw) must now draw, not
  # raise.
  def test_integers_max_value_outside_the_64_bit_range_draws_via_the_big_path
    assert_all_examples(integers(max_value: 2**70)) { |v| v <= 2**70 }
  end

  # max_value < min_value is caught before either dispatch branch runs, even
  # when min_value alone is already outside int64_t's range.
  def test_integers_min_value_greater_than_max_value_raises_at_draw_time_even_with_a_big_min_value
    error = assert_raises(Hegel::Error) do
      Hegel.test(verbosity: :quiet) { |tc| tc.draw(integers(min_value: 2**100)) }
    end

    assert_includes error.message, "max_value < min_value"
  end
end
