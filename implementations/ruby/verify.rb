# frozen_string_literal: true
require_relative "portable"

def compare(expected, actual, path = "")
  if expected.class == actual.class
    case expected
    when Hash
      if expected.keys.sort == actual.keys.sort
        expected.each { |k,v| compare(v, actual.fetch(k), "#{path}.#{k}") }
        return
      end
    when Array
      if expected.size == actual.size
        expected.each_index { |i| compare(expected[i],actual[i],"#{path}[#{i}]") }
        return
      end
    else
      return if expected.eql?(actual)
    end
  end
  raise "#{path}: expected #{expected.inspect[0,200]}, got #{actual.inspect[0,200]}"
end

runs = calls = replays = 0
skipped = Hash.new(0)
Dir.glob("../../fixtures/**/*.json", base: __dir__).each do |name|
  corpus = JSON.parse(File.read(File.join(__dir__,name)), symbolize_names: true)
  corpus.fetch(:runs).each_with_index do |example,i|
    request = Portable.decode(example.slice(:program,:seed))
    request[:budget] = example.fetch(:budget, corpus[:settings].fetch(:test_cases))
    begin
      actual = Portable.run(request)
    rescue NotImplementedError => e
      raise unless %w[float text binary tree ipv6 uuid ipv4].include?(e.message)
      skipped[e.message] += 1
      next
    end
    label = "#{name}[#{i}]"
    # JSON normalizes string-keyed dictionary draws to match parsed fixtures.
    compare(example.slice(:result,:trace), JSON.parse(JSON.generate(actual), symbolize_names: true), label)
    if example[:result][:status] == "fail"
      replay = Portable.run(request, blob: example[:result].fetch(:blob))
      compare([example[:trace].last], replay[:trace], label + ".replay")
      replays += 1
    end
    runs += 1
    calls += actual[:trace].size
  end
end
raise "empty corpus" if runs.zero?
p runs:, calls:, replays:, skipped:
