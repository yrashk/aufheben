# frozen_string_literal: true
require "hegel"
require "json"
require "stringio"
require "minitest/autorun"

# Run once per load path. The original Python binding drew from its two
# children concurrently. Here both schedules run on a single thread.
class BranchApiTest < Minitest::Test
  class Found < StandardError; end

  def draw(tc)
    if tc.respond_to?(:draw_integer)
      tc.draw_integer(0, 10)
    else
      tc.draw(Hegel.integers(min_value: 0, max_value: 10))
    end
  end

  def test_nested_branch_shrinking
    output = StringIO.new
    blob = nil
    options = if Hegel.respond_to?(:integers)
                {on_failure: ->(report) { blob = report.blob }}
              else
                {output: output}
              end
    calls = 0
    body = lambda do |tc|
      calls += 1
      leaf = tc.branch.branch
      x = if leaf.respond_to?(:draw_integer)
            leaf.draw_integer(0, 100)
          else
            leaf.draw(Hegel.integers(min_value: 0, max_value: 100))
          end
      raise Found, x.to_s if x >= 4
    end
    error = assert_raises(Found) do
      Hegel.test(seed: 1, test_cases: 20, **options, &body)
    end
    assert_equal "4", error.message
    assert_equal 118, calls
    blob ||= output.string[/Reproduction blob: (\S+)/, 1]
    error = assert_raises(Found) { Hegel.test(reproduce_failure: blob, **options, &body) }
    assert_equal "4", error.message
    assert_equal 119, calls
  end

  def test_pair_in_one_child_with_unequal_bounds
    [[3, 10, [0, 7], 75], [10, 3, [4, 3], 88]].each do |a, b, expected, count|
      calls = 0
      output = StringIO.new
      blob = nil
      options = if Hegel.respond_to?(:integers)
                  {on_failure: ->(report) { blob = report.blob }}
                else
                  {output: output}
                end
      body = lambda do |tc|
        calls += 1
        child = tc.branch
        pair = [a, b].map do |hi|
          if child.respond_to?(:draw_integer)
            child.draw_integer(0, hi)
          else
            child.draw(Hegel.integers(min_value: 0, max_value: hi))
          end
        end
        raise Found, pair.inspect if pair.sum >= 7
      end
      error = assert_raises(Found) { Hegel.test(seed: 1, test_cases: 1, **options, &body) }
      assert_equal expected.inspect, error.message
      assert_equal count, calls
      blob ||= output.string[/Reproduction blob: (\S+)/, 1]
      error = assert_raises(Found) { Hegel.test(reproduce_failure: blob, **options, &body) }
      assert_equal expected.inspect, error.message
      assert_equal count+1, calls
    end
  end

  def test_sibling_shrinking_preserves_creation_order
    blobs = [false, true].map do |reverse|
      calls = 0
      output = StringIO.new
      reported = nil
      options = if Hegel.respond_to?(:integers)
                  {on_failure: ->(report) { reported = report.blob }}
                else
                  {output: output}
                end
      body = lambda do |tc|
        calls += 1
        children = [tc.branch, tc.branch]
        children.reverse! if reverse
        values = children.map do |child|
          if child.respond_to?(:draw_integer)
            child.draw_integer(0, 100)
          else
            child.draw(Hegel.integers(min_value: 0, max_value: 100))
          end
        end
        raise Found, values.inspect if values.sum >= 4
      end
      failure = assert_raises(Found) { Hegel.test(seed: 1, test_cases: 1, **options, &body) }
      assert_equal (reverse ? [4, 0] : [0, 4]).inspect, failure.message
      assert_equal 111, calls
      blob = reported || output.string[/Reproduction blob: (\S+)/, 1]
      replay = assert_raises(Found) { Hegel.test(reproduce_failure: blob, **options, &body) }
      assert_equal failure.message, replay.message
      assert_equal 112, calls
      blob
    end
    assert_equal blobs.first, blobs.last
  end

  def test_sibling_order_against_python_baseline
    path = File.expand_path("../../../baselines/reports/python-clones.json", __dir__)
    JSON.parse(File.read(path)).fetch("runs").each do |example|
      [false,true].product([nil,example["blob"]]).each do |reverse, blob|
        calls = []
        output = StringIO.new
        reported = nil
        options = if Hegel.respond_to?(:integers)
                    {on_failure: ->(report) { reported = report.blob }}
                  else
                    {output: output}
                  end
        assert_raises(Found) do
          Hegel.test(seed: example["seed"], test_cases: 1, reproduce_failure: blob, **options) do |tc|
            a, b = tc.branch, tc.branch
            x, y = (reverse ? [b,a] : [a,b]).map { |child| draw(child) }
            calls << [draw(tc), *(reverse ? [y,x] : [x,y])]
            raise Found
          end
        end
        assert_equal [example["values"]] * (blob ? 1 : example["calls"]), calls
        assert_equal example["blob"], reported || output.string[/Reproduction blob: (\S+)/, 1]
      end
    end
  end
end
