# frozen_string_literal: true

require "minitest/autorun"
require "hegel"

class PublicApiTest < Minitest::Test
  def test_core_entry_point_has_the_upstream_keyword_contract
    assert_equal [
      [ :key, :test_cases ],
      [ :key, :seed ],
      [ :key, :reproduce_failure ],
      [ :key, :on_failure ],
      [ :block, :property ]
    ], Hegel.method(:test).parameters

    refute_respond_to Hegel, :check
    refute_respond_to Hegel, :replay
  end

  def test_generator_entry_points_have_upstream_keyword_contracts
    assert_equal [ [ :key, :min_value ], [ :key, :max_value ] ], Hegel.method(:integers).parameters
    assert_equal [ [ :req, :elements ], [ :key, :min_size ], [ :key, :max_size ] ],
      Hegel.method(:arrays).parameters
  end

  def test_assumption_methods_have_the_upstream_contract
    assert_equal [ [ :req, :condition ] ], Hegel::TestCase.instance_method(:assume).parameters
    assert_empty Hegel::TestCase.instance_method(:reject).parameters
  end

  def test_public_entry_points_reject_old_and_internal_keywords
    %i[ max_examples native failure_exceptions propagate_exceptions ].each do |keyword|
      assert_raises(ArgumentError) { Hegel.test(**{ keyword => 1 }) {} }
    end

    assert_raises(ArgumentError) { Hegel.integers(min: 0, max: 1) }
    assert_raises(ArgumentError) { Hegel.arrays(Hegel.integers, min: 0, max: 1) }
  end

  def test_public_entry_point_validates_upstream_options
    assert_raises(ArgumentError) { Hegel.test(test_cases: 0) {} }
    assert_raises(ArgumentError) { Hegel.test(test_cases: 2**64) {} }
    assert_raises(ArgumentError) { Hegel.test(seed: -1) {} }
    assert_raises(ArgumentError) { Hegel.test(seed: 2**64) {} }
    assert_raises(ArgumentError) { Hegel.test(reproduce_failure: "") {} }
    assert_raises(ArgumentError) { Hegel.test(reproduce_failure: 123) {} }
  end

end
