# frozen_string_literal: true
require "hegel"
require "stringio"
require "minitest/autorun"

class CountedApiTest < Minitest::Test
  class Found < StandardError; end

  def test_only_consumed_readings_contribute
    tape = "AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="
    options = Hegel.respond_to?(:integers) ? {on_failure: ->(_) {}} : {output: StringIO.new}
    error = assert_raises(Found) do
      Hegel.test(reproduce_failure: tape, **options) do |tc|
        prices = tc.draw_counted(max_count: 8, sized: true)
        raise Found, prices.inspect if prices.sum == 7
      end
    end
    assert_equal "[3, 4]", error.message
  end

  def test_filtered_counts_and_replay
    {0 => 33, 1 => 368, 2 => 380, 3 => 390, 7 => 81, 10 => 103}.each do |minimum, expected|
      calls = 0
      blob = nil
      output = StringIO.new
      options = if Hegel.respond_to?(:integers)
                  {on_failure: ->(report) { blob = report.blob }}
                else
                  {output: output}
                end
      body = lambda do |tc|
        calls += 1
        xs = tc.draw_counted(max_count: 10, sized: true)
        tc.assume((xs.length % [1,minimum].max).zero?)
        raise Found, xs.inspect if xs.length >= minimum
      end
      error = assert_raises(Found) { Hegel.test(seed: 42, test_cases: 32, **options, &body) }
      assert_equal expected, calls
      assert_equal ([0]*minimum).inspect, error.message
      blob ||= output.string[/Reproduction blob: (\S+)/, 1]
      replay = assert_raises(Found) { Hegel.test(reproduce_failure: blob, **options, &body) }
      assert_equal error.message, replay.message
      assert_equal expected+1, calls
      assert_raises(Hegel::Error) do
        Hegel.test(reproduce_failure: blob, **options) { |tc| tc.draw_counted(max_count: 10, sized: true) }
      end
    end
  end
end
