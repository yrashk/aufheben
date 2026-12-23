# frozen_string_literal: true

module Hegel
  class TestCase
    def recursion_target(limit)
      span(:int) do
        value = prefix
        if value.nil?
          value = @rng ? @rng.between64(2, limit) : 2
        elsif !value.is_a?(Integer) || !value.between?(2, limit)
          raise ReproductionMismatch, "invalid leaf target" unless @rng
          value = [3, limit].min
        end
        @nodes << {type: "integer", value:, was_forced: false,
                   constraints: {min_value: 2, max_value: limit, weights: nil, shrink_towards: 0}}
        value
      end
    end

    # Record the forced value even if the slot is missing or holds a
    # different choice. Validate all ordinary positions as usual.
    def forced_decision(p, value)
      raise Interrupted if @choice_limit && @nodes.size >= @choice_limit
      (@forced_slots ||= []) << @nodes.size if @tape && !@rng
      @nodes << {type: "boolean", value: value, was_forced: true, constraints: {p: p}}
      value
    end

    def normalize_forced_slots(tape)
      return tape unless @forced_slots
      tape.dup.tap { |xs| @forced_slots.each { |i| xs[i] = @nodes[i][:value] } }
    end

    def recursion_retry(suggested, forced)
      span(:bool) do
        next forced_decision(0.5, false) if forced
        v = prefix
        value = v.nil? ? !!@rng && suggested : v != false
        @nodes << {type: "boolean", value:, was_forced: forced, constraints: {p: 0.5}}
        value
      end
    end
  end

  # Per-draw estimates survive retries but never leak into another example.
  class Recursion
    GROW = 0.95
    def initialize(tc, leaf, depth, leaves, extend)
      @tc, @leaf, @depth, @limit, @extend = tc, leaf, depth, leaves, extend
      @children = @branches = 0
    end

    def arity = (0.5 + @children) / (0.25 + @branches)

    def price(n = @budget.clamp(2, 2**32))
      [GROW, (n - 1).fdiv(n * [1, arity + @attempt].max - 1)].min
    end

    # Find the depth at which to interpolate from rapid growth to the tail.
    def profile(tail)
      return [0, tail, 1] if @depth.zero?
      a = arity
      low = (1 - tail) / (1 - tail * a)
      high = 1 - GROW + GROW * a * low
      level = 0
      while high < @budget && level < [4096, @depth].min
        following = 1 - GROW + GROW * a * high
        break if following - high < 1e-9
        low, high = high, following
        level += 1
      end
      return [level, GROW, high] if high <= @budget
      return [level, tail, low] if low >= @budget
      [level, tail + (GROW - tail) * ((@budget - low) / (high - low)), @budget]
    end

    def probability(depth)
      return 0.0 if depth >= @depth
      return price if @budget == 1
      tail = price(2)
      level, middle = profile(tail)
      return GROW if depth < level
      depth == level ? middle : tail
    end

    def coin(p)
      @tc.span(:bool) { p.zero? ? @tc.forced_decision(p, false) : @tc.boolean(p) }
    end

    def subtree(depth)
      unless coin(probability(depth))
        throw @overflow if @leaves >= @limit
        @leaves += 1
        return @tc.generate(@leaf)
      end
      count = 0
      child = Generator.new(:recursive) do |owner|
        unless @active && owner.equal?(@tc)
          raise Error, "recursive: a subtree generator was drawn outside the draw that made it"
        end
        count += 1
        subtree(depth + 1)
      end
      branch = @extend.call(child)
      raise Error, "recursive: the block must return a generator, got #{branch.inspect}" unless branch.is_a?(Generator)
      value = @tc.generate(branch)
      @branches += 1
      @children += count
      value
    end

    def draw
      @active = true
      target = @limit >= 2 && coin(0.75) ? @tc.recursion_target(@limit) : 1
      retries = 0
      @overflow = Object.new
      9.times do |attempt|
        @attempt, @leaves = attempt, 0
        @budget = [target >> attempt, 1].max
        initial = price
        catch(@overflow) do
          value = subtree(0)
          retry_draw = if @budget == 1
                         price - initial > 0.05
                       else
                         @leaves * 2 < @budget && @budget <= 2 * profile(0.0).last
                       end
          return value unless @tc.recursion_retry(retry_draw, retries >= 2)
          retries += 1
        end
      end
      raise Interrupted
    ensure
      @active = false
    end
  end

  module Builders
    def recursive(leaf, max_depth: 32, max_leaves: 100, &extend)
      Generator.new(:recursive) do |tc|
        raise Error, "recursive: block is required" unless extend
        raise Error, "recursive: leaf must be a generator, got #{leaf.inspect}" unless leaf.is_a?(Generator)
        {max_depth:, max_leaves:}.each do |name, value|
          next if value.is_a?(Integer) && value.between?(0, Stream::MASK)
          raise Error, "recursive: #{name} must be an Integer between 0 and 2**64 - 1, got #{value.inspect}"
        end
        Recursion.new(tc, leaf, max_depth, max_leaves, extend).draw
      end
    end
  end
end
