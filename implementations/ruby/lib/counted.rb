# frozen_string_literal: true

module Hegel
  class TestCase
    # Unlike an array generator the count and elements are direct draws.
    def draw_counted(max_count:, sized: false)
      raise ArgumentError, "invalid maximum count" unless max_count.is_a?(Integer) && max_count >= 0
      @root ||= [:counted, max_count, sized]
      count = draw(Generator.new(:integer) { |tc| tc.integer(0, max_count) })
      bound = sized ? max_count / [1, count].max : max_count
      element = Generator.new(:integer) { |tc| tc.integer(0, bound) }
      Array.new(count) { draw(element) }
    end
  end

  # Reduce failures determined by the count. Each probe runs the original
  # callback, including attempts whose prefix ends before the last draw.
  class Counted
    def initialize(initial, hi, sized, &evaluate)
      @initial, @hi, @sized, @evaluate = initial, hi, sized, evaluate
      @n = initial.first
      @smallest = initial
    end

    def limit(k) = @sized ? @hi / [1, k].max : @hi
    def zeros(k) = [k] + [0]*k

    def probe(prefix, extra = 0, adopt = false)
      trial = @evaluate.call(prefix, extra, adopt)
      if trial.error
        values = trial.tc.values
        @smallest = values if (values <=> @smallest).negative?
      end
      trial
    end

    def run
      return empty if @n.zero?
      if @n > 10
        return coarse ? empty : @smallest
      end
      return empty if probe([0]).error
      return @smallest if @hi > 10

      # Test each shorter count with the old suffix, then three independent
      # continuations. Discover the first failing count from actual verdicts.
      prior = []
      k = 1
      while k < @n
        prefix = [k] + @initial[1,k]
        prior << prefix
        break if probe(prefix, 0, true).error
        3.times { prior << probe([k], 16).tc.values }
        k += 1
      end
      case k
      when 1
        first = @initial[1]
        if first.positive? && !probe([1,0]).error && first > 1
          2.times { probe([first]) } unless first == @n
          probe([1,1], 0, true)
        end
        sweep(1, { [1,first] => true })
      when 2 then two(prior)
      else many(k, prior)
      end
      # A user callback can depend on element values too. Keep an actual
      # failing tape if the all-zero suffix did not reproduce.
      @smallest
    end

    def coarse
      @initial.each_with_index do |x,i|
        probe(@initial.dup.tap { |xs| xs[i] = 0 }) if x.between?(1,10)
      end
      best = @initial
      @initial.uniq.each do |x|
        next if x.zero? || @initial.count(x) == 1
        break if x == @n
        best = best.map { |v| v == x ? 0 : v }
        probe(best, 0, true)
      end
      probe([0], 0, true).error
    end

    def empty
      (@n > 10 ? 2 : 1).times do
        [1,@hi].uniq.each { |k| probe([k], 16) } if @hi.positive?
        6.times do
          (2...[@hi,6].min).each { |k| probe([k]) unless k == @n }
        end
      end
      [0]
    end

    def two(prior)
      a, b = @initial[1,2]
      seen = prior.select { |xs| xs.first == 1 }.map(&:last)
      shorter = lambda do |v|
        next if seen.include?(v) || v > limit(2)
        seen << v
        probe([1,v])
      end
      probe([2,0,b]) unless a.zero?
      probe([2,a,0]) unless b.zero?
      shorter.call(1) if a == 2
      probe([2,0,0], 0, true) if a.positive? && b.positive?
      [0,1,2,4,3,7,8,limit(2)].each(&shorter)
      sweep(2, { [2,a,0] => true, [2,0,b] => true })
    end

    def bisect(k)
      x = k/2
      while x < k
        yield x
        x = [x+1, (k+x)/2].max
      end
    end

    def many(k, prior)
      seen = (prior + [@initial]).to_h { |xs| [xs,true] }
      attempt = lambda do |xs, adopt = false|
        next if seen.key?(xs)
        seen[xs] = true
        probe(xs, 0, adopt)
      end
      best = [k] + @initial[1,k]
      (1..k).each { |i| attempt.call(best.dup.tap { |xs| xs[i] = 0 }) }
      loop do
        before = best
        best.uniq.each do |v|
          next if v.zero? || best.count(v) < 2
          if v == k
            [k/2,k-2,k-1].each { |n| attempt.call(best.take(n+1).map { |x| x == k ? n : x }) }
          end
          if best.drop(1).count(v) >= 2
            best = [k] + best.drop(1).map { |x| x == v ? 0 : x }
            attempt.call(best, true)
          end
        end
        break if best == before
      end
      (1..k).each do |i|
        best = best.dup
        best[i] = 0
        attempt.call(best, true)
      end

      # Only an unseen prefix needs a callback for a deletion overrun.
      ([1,k-8].max...k).each do |i|
        prefix = zeros(k-1).take(i+1)
        attempt.call(prefix) unless seen.keys.any? { |xs| xs.take(i+1) == prefix }
      end
      masked = k - (1 << (k.bit_length-1))
      [1,masked,k/2,k/3,k/5,k/7,k/10,k-2,k-1].each { |n| attempt.call(zeros(n)) if n.positive? }
      bisect(k) { |n| attempt.call(zeros(n)) }
      (1...[8,k].min).each do |i|
        bisect(k) do |n|
          attempt.call(zeros(n).tap { |xs| xs[i] = k-n }) if i <= n && k-n <= limit(k)
        end
      end
      (1...[4,k].min).each do |i|
        [2,4,3,7,8,limit(k)].each do |v|
          attempt.call(zeros(k-1).tap { |xs| xs[i] = v }) if v <= limit(k)
        end
      end
      sweep(k, seen)
    end

    def sweep(k, seen)
      bound = limit(k)
      suffix = @smallest[1,k]
      base = suffix.first
      changed = @initial[1,k] != suffix
      once = lambda do |xs, extra|
        next if seen.key?(xs)
        seen[xs] = true
        probe(xs, extra)
      end
      elements = lambda do |values, extra|
        (1..k).each do |i|
          values.each { |v| once.call(zeros(k).tap { |xs| xs[i] = v }, extra) }
        end
      end
      (changed ? 2 : 1).times do
        [k+1,@hi].uniq.each { |n| probe([n]+suffix, 16) if n > k && n <= @hi }
        elements.call([[base+1,bound].min,bound], 16)
        6.times do
          (1..5).each do |delta|
            n = k+delta
            if n <= @hi
              probe([n]+suffix) unless n == k+1 || n == @hi || (n == @n && !changed)
              5.times { probe([n], k) } if limit(n) != bound
            end
            once.call(zeros(k-delta), 0) if k >= 3 && k > delta
          end
          elements.call((base+1)..[base+5,bound].min, 0)
        end
      end
    end
  end
end
