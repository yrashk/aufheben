# frozen_string_literal: true
# Selected from meganemura's test/hegel/test_generators.rb, test_generator.rb and test/support/conformance.rb.
require "minitest/autorun"
require "set"
require "hegel"
class TestGenerators < Minitest::Test
  include Hegel::Syntax::Methods
  QUIET_SETTINGS = {verbosity: :quiet}.freeze
  def assert_all_examples(generator)
    Hegel.test(**QUIET_SETTINGS) do |tc|
      value = tc.draw(generator)
      assert yield(value), "predicate failed for: #{value.inspect}"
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

  # Constructing a generator with an invalid combination of options must
  # not raise -- only drawing from it does (hegel-rust's own rule; see
  # lib/hegel/generators.rb).
  def test_invalid_generator_options_do_not_raise_until_draw_time
    generator = integers(min_value: 5, max_value: 1)

    assert_kind_of Hegel::Generator, generator
    assert_raises(Hegel::Error) { Hegel.test(verbosity: :quiet) { |tc| tc.draw(generator) } }
  end
  def test_arrays_draws_against_the_real_engine
    assert_all_examples(arrays(integers)) { |v| v.is_a?(Array) }
  end

  def test_arrays_min_size_bounds_the_length
    assert_all_examples(arrays(integers, min_size: 3)) { |v| v.length >= 3 }
  end

  def test_arrays_max_size_bounds_the_length
    assert_all_examples(arrays(integers, max_size: 3)) { |v| v.length <= 3 }
  end

  # arrays(integers): drawn against the real engine, an array's length
  # stays within its bound and every element is an Integer within its own
  # bound.
  def test_arrays_of_integers_have_bounded_length_and_in_range_elements
    assert_all_examples(arrays(integers(min_value: 0, max_value: 10), max_size: 5)) do |v|
      v.length <= 5 && v.all? { |x| x.is_a?(Integer) && x.between?(0, 10) }
    end
  end

  def test_arrays_max_size_less_than_min_size_raises_at_draw_time
    error = assert_raises(Hegel::Error) do
      Hegel.test(verbosity: :quiet) { |tc| tc.draw(arrays(integers, min_size: 5, max_size: 1)) }
    end

    assert_includes error.message, "max_size < min_size"
  end

  def test_arrays_min_size_negative_raises_at_draw_time
    error = assert_raises(Hegel::Error) do
      Hegel.test(verbosity: :quiet) { |tc| tc.draw(arrays(integers, min_size: -1)) }
    end

    assert_includes error.message, "must not be negative"
  end

  # max_size == min_size is the boundary the < check must not reject: it
  # names an exact length, not an empty range.
  def test_arrays_max_size_equals_min_size_returns_that_length
    assert_all_examples(arrays(integers, min_size: 3, max_size: 3)) { |v| v.length == 3 }
  end

  def test_arrays_unique_has_no_duplicates
    assert_all_examples(arrays(integers(min_value: 0, max_value: 20), unique: true)) { |v| v.uniq == v }
  end
  def test_just_always_returns_the_given_value
    assert_all_examples(just(42)) { |v| v == 42 }
  end

  # ---- sampled_from ----

  def test_sampled_from_draws_against_the_real_engine
    assert_all_examples(sampled_from([1, 2, 3])) { |v| [1, 2, 3].include?(v) }
  end

  def test_sampled_from_accepts_a_range_and_a_set
    assert_all_examples(sampled_from(1..3)) { |v| [1, 2, 3].include?(v) }
    assert_all_examples(sampled_from(Set[:a, :b])) { |v| %i[a b].include?(v) }
  end

  # Construction alone must not raise (the generator built here is empty,
  # the invalid case); only the draw below does.
  def test_sampled_from_empty_collection_raises_at_draw_time
    generator = sampled_from([])

    assert_kind_of Hegel::Generator, generator
    error = assert_raises(Hegel::Error) { Hegel.test(verbosity: :quiet) { |tc| tc.draw(generator) } }
    assert_includes error.message, "must not be empty"
  end

  def test_map_transforms_every_drawn_value_against_the_real_engine
    result = Hegel.test(test_cases: 30, verbosity: :quiet) do |tc|
      v = tc.draw(integers(min_value: 0, max_value: 100).map { |n| n * 2 })
      raise "not even: #{v}" unless v.even?
    end

    assert_nil result
  end

  def test_filter_only_yields_values_that_satisfy_the_predicate_against_the_real_engine
    result = Hegel.test(test_cases: 30, verbosity: :quiet) do |tc|
      v = tc.draw(integers(min_value: 0, max_value: 100).filter(&:even?))
      raise "not even: #{v}" unless v.even?
    end

    assert_nil result
  end

  # A predicate that never holds must not hang the run: libhegel's own
  # health check aborts it (see Hegel::Generator::Filtered), surfaced here
  # as Hegel::Error the same way any other run-level failure is.
  def test_filter_with_an_impossible_predicate_does_not_loop_forever
    assert_raises(Hegel::Error) do
      Hegel.test(verbosity: :quiet) do |tc|
        tc.draw(integers.filter { |_| false })
      end
    end
  end
  def test_text_draws_against_the_real_engine
    assert_all_examples(text) { |v| v.is_a?(String) }
  end

  def test_text_min_size_bounds_the_draw
    assert_all_examples(text(min_size: 5)) { |v| v.length >= 5 }
  end

  def test_text_max_size_bounds_the_draw
    assert_all_examples(text(max_size: 3)) { |v| v.length <= 3 }
  end

  def test_text_codec_restricts_the_alphabet
    assert_all_examples(text(codec: "ascii")) { |v| v.ascii_only? }
  end

  def test_text_min_codepoint_bounds_the_alphabet
    assert_all_examples(text(min_codepoint: 0x41)) { |v| v.codepoints.all? { |cp| cp >= 0x41 } }
  end

  def test_text_max_codepoint_bounds_the_alphabet
    assert_all_examples(text(max_codepoint: 0x7A)) { |v| v.codepoints.all? { |cp| cp <= 0x7A } }
  end

  def test_text_max_size_less_than_min_size_raises_at_draw_time
    error = assert_raises(Hegel::Error) do
      Hegel.test(verbosity: :quiet) { |tc| tc.draw(text(min_size: 5, max_size: 1)) }
    end

    assert_includes error.message, "max_size < min_size"
  end
  def test_text_never_draws_a_surrogate
    assert_all_examples(text(min_codepoint: 0xD700, max_codepoint: 0xE000)) do |v|
      v.valid_encoding? && v.codepoints.none? { |cp| cp.between?(0xD800, 0xDFFF) }
    end
  end

  def test_text_alphabet_string_restricts_the_alphabet
    Hegel.test(seed: 17, **QUIET_SETTINGS) do |tc|
      alphabet = tc.draw(text(codec: "ascii", min_size: 1))
      value = tc.draw(text(alphabet: alphabet))
      assert value.each_char.all? { |c| alphabet.include?(c) }, "#{value.inspect} left #{alphabet.inspect}"
    end
  end

  def test_text_single_character_alphabet_draws_only_that_character
    assert_all_examples(text(alphabet: "x", min_size: 1, max_size: 5)) { |v| v.match?(/\Ax{1,5}\z/) }
  end
  def test_text_empty_alphabet_draws_the_empty_string_when_max_size_is_zero
    assert_all_examples(text(alphabet: "", max_size: 0)) { |v| v == "" }
  end
  def test_binary_draws_against_the_real_engine
    assert_all_examples(binary) { |v| v.is_a?(String) && v.encoding == Encoding::BINARY }
  end

  def test_binary_min_size_bounds_the_draw
    assert_all_examples(binary(min_size: 5)) { |v| v.bytesize >= 5 }
  end

  def test_binary_max_size_bounds_the_draw
    assert_all_examples(binary(max_size: 3)) { |v| v.bytesize <= 3 }
  end

  def test_binary_max_size_less_than_min_size_raises_at_draw_time
    error = assert_raises(Hegel::Error) do
      Hegel.test(verbosity: :quiet) { |tc| tc.draw(binary(min_size: 5, max_size: 1)) }
    end

    assert_includes error.message, "max_size < min_size"
  end

  # max_size == min_size is the boundary the < check must not reject: it
  # names an exact length, not an empty range.
  def test_binary_max_size_equals_min_size_returns_that_length
    assert_all_examples(binary(min_size: 3, max_size: 3)) { |v| v.bytesize == 3 }
  end

  def assert_no_examples(generator, &predicate)
    assert_all_examples(generator) { |x| !predicate.call(x) }
  end

  def test_floats_draws_against_the_real_engine
    assert_all_examples(floats) { |v| v.is_a?(Float) }
  end

  def test_floats_min_value_bounds_the_draw
    assert_all_examples(floats(min_value: 0.0)) { |v| v >= 0.0 }
  end

  def test_floats_max_value_bounds_the_draw
    assert_all_examples(floats(max_value: 0.0)) { |v| v <= 0.0 }
  end
  def test_floats_fully_bounded_draws_neither_nan_nor_infinity_by_default
    assert_no_examples(floats(min_value: -1.0, max_value: 1.0)) { |v| v.nan? || v.infinite? }
  end

  def test_floats_allow_nan_false_rules_nan_out_when_unbounded
    assert_no_examples(floats(allow_nan: false)) { |v| v.nan? }
  end

  def test_floats_allow_infinity_false_rules_infinity_out_when_unbounded
    assert_no_examples(floats(allow_nan: false, allow_infinity: false)) { |v| v.infinite? }
  end

  # hegel-rust's src/generators/numeric.rs and hegel-go's primitives.go
  # each raise on these two combinations. The asserted substrings are the
  # ones those two messages carry.
  def test_floats_allow_nan_with_a_bound_raises_at_draw_time
    error = assert_raises(Hegel::Error) do
      Hegel.test(verbosity: :quiet) { |tc| tc.draw(floats(allow_nan: true, min_value: 0.0)) }
    end

    assert_includes error.message, "cannot have allow_nan=true with min_value or max_value"
  end

  def test_floats_allow_infinity_with_both_bounds_raises_at_draw_time
    error = assert_raises(Hegel::Error) do
      Hegel.test(verbosity: :quiet) { |tc| tc.draw(floats(allow_infinity: true, min_value: 0.0, max_value: 1.0)) }
    end

    assert_includes error.message, "cannot have allow_infinity=true with both min_value and max_value"
  end

  def test_floats_exclude_min_excludes_the_minimum
    assert_all_examples(floats(min_value: 0.0, max_value: 1.0, exclude_min: true)) { |v| v > 0.0 }
  end

  def test_floats_exclude_max_excludes_the_maximum
    assert_all_examples(floats(min_value: -1.0, max_value: 0.0, exclude_max: true)) { |v| v < 0.0 }
  end

  def test_floats_min_value_greater_than_max_value_raises_at_draw_time
    error = assert_raises(Hegel::Error) do
      Hegel.test(verbosity: :quiet) { |tc| tc.draw(floats(min_value: 5.0, max_value: 1.0)) }
    end

    assert_includes error.message, "max_value < min_value"
  end
  def test_floats_min_value_equals_max_value_returns_that_value
    assert_all_examples(floats(min_value: 1.0, max_value: 1.0)) { |v| v.between?(1.0, 1.0) }
  end

  def subnormal?(value)
    value != 0.0 && value.abs < Float::MIN
  end

  def test_floats_allow_subnormal_false_never_draws_a_subnormal
    assert_all_examples(floats(allow_nan: false, allow_infinity: false, allow_subnormal: false)) do |v|
      !subnormal?(v)
    end
  end
end
