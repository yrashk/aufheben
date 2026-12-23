# frozen_string_literal: true
require_relative "choices"
require_relative "recursive"
require_relative "strings"
require_relative "floats"
require_relative "shrink"
require_relative "siblings"
require_relative "branch_pair"
require_relative "counted"

module Hegel
  class Engine
    Outcome = Data.define(:tc, :verdict, :error)
    attr_reader :final, :blob

    def initialize(seed:, test_cases:, suppress: false, shrink_branches: true, shrink_counted: true, observer: nil, &property)
      raise ArgumentError, "property required" unless property
      unless test_cases.is_a?(Integer) && test_cases.between?(1, Stream::MASK)
        raise ArgumentError, "expected a positive test_cases budget"
      end
      @rng = Stream.seeded(seed || Random.new_seed & Stream::MASK)
      @shrink_branches = shrink_branches
      @shrink_counted = shrink_counted
      @budget, @suppress, @observer, @property = test_cases, suppress, observer, property
    end

    def invoke(stream, tape, phase, eligible = nil, partial = false, choice_limit: nil)
      tc = TestCase.new(stream, tape, choice_limit:, replaying: phase == "final")
      verdict = "pass"
      failure = nil
      begin
        @property.call(tc)
      rescue Rejected
        verdict = "reject"
      rescue Interrupted
        verdict = "interrupted"
      rescue ReproductionMismatch
        raise unless partial
        verdict = "interrupted"
      rescue Error
        raise
      rescue StandardError => e
        verdict, failure = "fail", e
      ensure
        tc.close
      end
      expected = phase == "final" && tape ? tc.replay_prefix : tape
      # Shrink candidates still require the complete input shape unless
      # a deletion interrupted the callback before it could finish.
      incomplete = partial && verdict == "interrupted"
      if !incomplete && !stream && tape && Blob.encode(tc.values, compress: false) != Blob.encode(expected, compress: false)
        raise ReproductionMismatch, "unused or invalid replay choices"
      end
      if @observer
        event = {draws: tc.drawn_values, verdict: verdict,
                 phase: phase, choice_nodes: phase == "unreported" ? nil : tc.nodes}
        event[:accepted] = eligible && verdict == "fail" unless eligible.nil?
        @observer.call(event)
      end
      Outcome.new(tc, verdict, failure)
    end

    def replay(blob)
      @final = invoke(nil, Blob.decode(blob), "final")
      case @final.verdict
      when "fail" then @blob = blob
      when "reject" then raise ReproductionMismatch, "reproduction was rejected by an assumption"
      else raise ReproductionMismatch, "reproduction passed instead of failing"
      end
      {status: "fail", draws: @final.tc.drawn_values, blob: blob}
    end

    def confirm(tape, count)
      count.times do
        raise ReproductionMismatch, "unstable failure" unless invoke(nil, tape, "unreported").error
      end
    end

    def reduce(tc)
      tape = tc.values
      if tc.root.is_a?(Array) && tc.root.first == :counted && tape.size == tape.first+1
        confirm(tape, @shrink_counted ? 5 : 4)
        return replay(Blob.encode(tape)) unless @shrink_counted
        reducer = Counted.new(tape, *tc.root.drop(1)) do |prefix, extra, adopt|
          stream = @rng.spawn if extra.positive?
          invoke(stream, prefix, "shrink", adopt, true, choice_limit: prefix.size+extra)
        end
        return replay(Blob.encode(reducer.run))
      end
      depth, leaf = 0, tc.nodes
      branched = tape.any? { |v| v.is_a?(Blob::CloneRecord) }
      if @shrink_branches && tc.integer_siblings?
        confirm(tape, 5)
        reducer = Siblings.new(tc.nodes, @rng) do |choices, eligible, partial|
          invoke(nil, choices, "shrink", eligible, partial).verdict == "fail"
        end
        return replay(Blob.encode(reducer.run))
      end
      if branched && @shrink_branches
        while leaf.size == 1 && leaf.first[:type] == "clone"
          depth += 1
          leaf = leaf.first[:value]
        end
      end
      if depth.positive? && BranchPair.supported?(leaf)
        confirm(tape, 5)
        reducer = BranchPair.new(leaf, depth, @rng) do |choices, eligible, partial|
          invoke(nil, choices, "shrink", eligible, partial).verdict == "fail"
        end
        return replay(Blob.encode(reducer.run))
      end
      if branched && !(depth.positive? && leaf.size == 1 && leaf.first[:type] == "integer")
        confirm(tape, 4)
        return replay(Blob.encode(tape))
      end
      list = tc.root.is_a?(Array) && tc.root.take(2) == [:list,:integer] &&
             tc.root[2] < tc.root.last &&
             tape.size >= 3 && tape.size.odd? && tc.nodes.each_with_index.all? do |node,i|
               i.odd? ? node[:constraints][:min_value] == 0 : node[:value] == (i < tape.size-1)
             end
      pair = tc.root == [:list,:integer,2,2] && tape.size == 2 &&
             tc.nodes.all? { |node| node[:constraints][:min_value] == 0 }
      if depth.positive? || pair || list || (tape.size == 1 && tape.first.is_a?(Integer))
        confirm(tape, 5)
        bounds = leaf[list ? 1 : 0][:constraints]
        values = depth.zero? ? tape.grep(Integer) : [leaf.first[:value]]
        shrinker = Shrink.new(values, bounds[:min_value], bounds[:max_value],
                              (pair || list) ? tc.root.last : nil, @rng, (pair || list) ? tc.root[2] : 0, depth:) do |choices, eligible, partial|
          coarse = depth.zero? && !pair && !list && bounds[:min_value].zero? && tape.first <= 10 && choices == [0]
          invoke(nil, choices, "shrink", eligible && !coarse, partial).verdict == "fail"
        end
        tape = shrinker.run
      end
      replay(Blob.encode(tape))
    end

    def run
      seen = {}
      pending = nil
      valid = invalid = 0
      while valid < @budget
        prefix = begin
          pending&.next
        rescue StopIteration
          nil
        end
        stream = valid + invalid == 0 && @budget > 1 ? nil : @rng.spawn
        outcome = invoke(stream, prefix, "generate")
        tc = outcome.tc
        seen[tc.values] = true
        case outcome.verdict
        when "fail" then return reduce(tc)
        when "pass"
          valid += 1
          pending = tc.proposals(@rng, seen) if !prefix && valid >= 10
        else
          invalid += 1
          if valid < 10 && invalid >= 50 && !@suppress
            return {status: "health_check", check: "filter_too_much"}
          end
          return {status: valid.zero? ? "unsatisfiable" : "pass"} if invalid > 458 + 100*valid
        end
        break if tc.nodes.empty?
      end
      {status: valid.zero? ? "unsatisfiable" : "pass"}
    end
  end
end
