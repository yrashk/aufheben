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
      Hegel.test(seed: 1, test_cases: 20, shrink_branches: true, **options, &body)
    end
    assert_equal "4", error.message
    assert_equal 118, calls
    blob ||= output.string[/Reproduction blob: (\S+)/, 1]
    error = assert_raises(Found) { Hegel.test(reproduce_failure: blob, **options, &body) }
    assert_equal "4", error.message
    assert_equal 119, calls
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
