# frozen_string_literal: true
require "minitest/autorun"
require "stringio"
require_relative "../portable"

class AdaptedTest < Minitest::Test
  include Hegel::Syntax::Methods
  class Found < StandardError; end

  def test_worker_uses_the_adaptation
    {integer: :Integer, boolean: :Boolean, list: :Array, constant: :Just,
     sample: :SampledFrom, branch: :OneOf, tuple: :Tuple}.each do |kind, name|
      generator = Portable.compile(kind: kind.to_s, parts: [], values: [1], minimum: 0)
      assert_instance_of Hegel::Generators.const_get("#{name}Generator"), generator
    end
  end

  def test_replay_and_changed_predicate
    output = StringIO.new
    gen = integers(min_value: -12, max_value: 12)
    property = ->(tc) { raise Found if tc.draw(gen) >= 4 }
    assert_raises(Found) { Hegel.test(seed: 10, output: output, &property) }
    blob = output.string[/Reproduction blob: (\S+)/, 1]
    refute_nil blob
    assert_raises(Found) { Hegel.test(reproduce_failure: blob, verbosity: :quiet, &property) }
    assert_raises(Hegel::ReproductionMismatch) do
      Hegel.test(reproduce_failure: blob) { |tc| raise Found if tc.draw(gen) > 12 }
    end
  end
end
