# frozen_string_literal: true

require "hegel"
require "json"
require "stringio"
LEGACY = ARGV.first == 'hiasinho'
G = LEGACY ? Hegel : Hegel::Generators
class Counterexample < StandardError; end

def check(program:, seed:, budget:, blob: nil)
  p = program
  events = []
  status = "pass"
  options = LEGACY ? {} : {verbosity: :quiet, print_blob: false,
             derandomize: false, database: nil, stop_on_first_failure: true,
             phases: [:generate, :shrink],
             suppress_health_check: p[:suppress_filter] ? [:filter_too_much] : nil,
             output: StringIO.new}
  Hegel.test(test_cases: budget, seed: seed, reproduce_failure: blob, **options) do |tc|
    events << {draws: [], verdict: "interrupted"}
    ints = ->(lo = p[:lo], hi = p[:hi]) { G.integers(min_value: lo, max_value: hi) }
    draws = case p[:kind]
            when "boolean" then [tc.draw(G.booleans)]
            when "weighted" then [tc.draw(G.booleans(p: p[:p]))]
            when "integer" then [tc.draw(ints.call)]
            when "affine" then [tc.draw(ints.call.map { |v| v * p[:scale] + p[:offset] })]
            when "list" then [tc.draw(G.arrays(ints.call, min_size: p[:minimum], max_size: p[:maximum]))]
            when "dependent"
              a = tc.draw(ints.call)
              b = tc.draw(ints.call)
              [a, b, tc.draw(ints.call(*[a, b].minmax))]
            else raise "unsupported"
            end
    x = p[:kind] == "list" ? draws.first.sum : draws.first
    events[-1] = {draws: draws, verdict: "pass"}
    if (p[:even_only] && x.odd?) || (p[:multiple_of] && x % p[:multiple_of] != 0)
      events.last[:verdict] = "reject"
      tc.assume(false)
    end
    if p[:fail_at] && x >= p[:fail_at] && x <= p.fetch(:fail_through, x)
      events.last[:verdict] = "fail"
      raise Counterexample
    end
  end
  {trace: events, status: status}
rescue Counterexample
  {trace: events, status: "fail"}
rescue StandardError => e
  case e.message
  when /filter_too_much|FilterTooMuch/i then {trace: events, status: "health_check"}
  when /unsatisfiable/i then {trace: events, status: "unsatisfiable"}
  else raise
  end
end

STDOUT.sync = true
puts JSON.generate(runtime: RUBY_VERSION, binding: Hegel::VERSION, core: LEGACY ? Hegel::Native::RELEASE : Hegel::LIBHEGEL_VERSION)
STDIN.each_line do |line|
  data = JSON.parse(line, symbolize_names: true)
  puts JSON.generate(check(**data))
rescue StandardError => e
  puts JSON.generate(error: e.inspect)
end
