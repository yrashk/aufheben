# frozen_string_literal: true

module Hegel
  # Two sibling integer choices. Tape positions follow branch creation,
  # while the callback controls which choice gets consumed first.
  class Siblings
    def initialize(nodes, stream, &evaluate)
      leaves = nodes.map { |node| node[:value].first }
      @bounds = leaves.map { |leaf| leaf[:constraints].values_at(:min_value, :max_value) }
      @best = leaves.map { |leaf| leaf[:value] }
      @stream, @evaluate = stream, evaluate
      @cache = { @best => true }
    end

    def tape(pair)
      pair.map { |x| Blob::CloneRecord.new(x.nil? ? [] : [x]) }
    end

    def probe(pair, eligible = false)
      partial = pair.size < 2 || pair.include?(nil)
      return @evaluate.call(tape(pair), false, true) if partial
      @cache.fetch(pair) { @cache[pair] = @evaluate.call(tape(pair), eligible, false) }
    end

    def structural(first)
      a, b = @best
      # Before the first interruption, resolve a donor from the second
      # branch against the first branch's bounds to predict cached prefixes.
      lo, hi = @bounds.first
      prefix = b
      if first && !b.between?(lo, hi)
        prefix = 0.clamp(lo, hi)
        unless b == 0.clamp(*@bounds.last)
          prefix += prefix < hi ? 1 : -1 if hi > lo
        end
      end
      2.times { probe([b]) } unless @cache.any? { |(x, _), _| x == prefix }
      probe([nil, nil]) if a == b
      probe([nil, nil])
      probe([nil, b])
      probe([a, nil])
    end

    def descend
      @bounds.each_with_index do |(lo,hi), i|
        child = Shrink.new([@best[i]], lo, hi, nil, @stream, depth: 1) do |choices, eligible, _|
          pair = @best.dup
          pair[i] = choices.first.children.first
          probe(pair, eligible)
        end
        @best = @best.dup
        @best[i] = child.reduce_leaf
      end
    end

    def run
      initial = @best
      structural(true)
      loop do
        previous = @best
        descend
        break if @best == previous
      end
      if @best != initial
        descend
        structural(false)
      end
      tape(@best)
    end
  end
end
