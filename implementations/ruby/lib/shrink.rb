# frozen_string_literal: true
module Hegel
  # Reducer for a scalar or an array of nonnegative integers. All candidates
  # are evaluated by running the original property with a replacement tape.
  class Shrink
    def initialize(values, low, high, maximum, stream, minimum = 0, depth: 0, &evaluate)
      @depth = depth
      @fixed = minimum == maximum
      @minimum, @partials = minimum, {}
      @reflected = !maximum && high.negative?
      @origin = maximum ? 0 : 0.clamp(low, high)
      low, high = @reflected ? [0, high-low] : [low-@origin, high-@origin]
      values = values.map { |x| @reflected ? @origin-x : x-@origin }
      @best = @checkpoint = values
      @lo, @hi, @maximum = low, high, maximum
      @stream, @evaluate = stream, evaluate
      @seen = { values => true }
      @improvements = 0
      @changed = {}
    end

    def search
      k = 1
      k = k < 5 ? k + 1 : k * 2 while yield(k)
      return if k <= 5
      a, b = k/2, k
      while b - a > 1
        mid = (a+b)/2
        yield(mid) ? a = mid : b = mid
      end
    end

    def factors(n)
      d = 2
      while d <= 1000 && d*d <= n
        if n % d == 0
          yield d
          n /= d while n % d == 0
        end
        d += 1
      end
      yield n if n > 1
    end

    def minimize(i)
      yield 0
      yield 1
      n = @best[i].abs
      search { |k| k < n.bit_length && yield(n % (1 << (n.bit_length-k))) }
      base = @best[i].abs
      if base > 255
        yield base >> (base.bit_length - 8)
        yield base & 255
      end
      while @best[i].abs > 0
        before = @best[i].abs
        search { |k| yield(before >> k) }
        [3,5,7,10].each { |d| yield @best[i].abs/d if @best[i].abs >= d }
        factors(@best[i].abs) { |d| yield @best[i].abs/d if d > 7 }
        [10,2].each do |radix|
          n, power = @best[i].abs, radix
          while power < n && n % power == 0
            if n % (power * radix) != 0
              yield power
              break
            end
            power *= radix
          end
        end
        [2,1].each do |step|
          n = @best[i].abs
          search { |k| n >= k*step && yield(n - k*step) }
        end
        break if before == @best[i].abs
      end
      n = @best[i].abs
      keep, step = 2, 1
      while n.bit_length > 8 && keep < n.bit_length
        prefix = n >> (n.bit_length - keep)
        break if replace(i, @best[i].negative? ? -prefix : prefix)
        step = keep/2 if keep >= 8 && (keep & (keep-1)).zero?
        keep += step
      end
    end

    def rank(x) = 2*x.abs - (x > 0 ? 1 : 0)
    def order(xs) = [xs.size, xs.map { |x| rank(x) }]
    def tape(xs)
      return xs if @fixed
      return xs.flat_map { |x| [true,x] } + [false] if @maximum
      nest([@reflected ? @origin-xs.first : @origin+xs.first], @depth)
    end

    def nest(values, level)
      level.times { values = [Blob::CloneRecord.new(values)] }
      values
    end

    def attempt(xs, mode = :reduce)
      return false if @improvements >= 500 || xs.size < @minimum
      better = (order(xs) <=> order(@best)).negative?
      return false if !better && mode == :reduce
      eligible = better && mode != :inspect
      unless @seen.key?(xs) && mode != :continuation
        @stream.spawn if mode == :probe
        @seen[xs] = @evaluate.call(tape(xs), eligible, false)
      end
      return false unless eligible && @seen[xs]
      @improvements += 1
      @best = xs
      if xs.size == @checkpoint.size
        xs.each_index { |i| @changed[i] = true if xs[i] != @checkpoint[i] }
      else
        @changed.clear
      end
      true
    end

    def replace(i, x, mode = :reduce)
      return true if @best[i] == x
      return false unless x.between?(@lo, @hi)
      xs = @best.dup
      xs[i] = x
      attempt(xs, mode)
    end

    def neighbor(i, delta, mode = :inspect, anchor = @best[i])
      paired = [-@lo, @hi].min
      distance = anchor.abs
      j = (distance <= paired ? rank(anchor) : distance + paired) + delta
      return unless j.between?(0, @hi-@lo)
      x = if j <= 2*paired
            j.odd? ? (j+1)/2 : -(j/2)
          else
            @hi > -@lo ? j-paired : paired-j
          end
      replace(i, x, mode)
    end

    def lower_offset
      active = @changed.keys.select { |i| @best[i] > 0 }
      return if active.size < 2
      base = @best
      offset = base.values_at(*active).min
      search do |k|
        k <= offset && attempt(base.each_index.map { |i| active.include?(i) ? base[i]-k : base[i] })
      end
      @changed.clear
      @checkpoint = @best
    end

    def repeat
      loop do
        previous = @best
        yield
        break if previous == @best
      end
    end

    def binary
      repeat do
        @best.each_index do |i|
          minimize(i) do |v|
            ok = replace(i, v) || (v > 0 && replace(i, -v))
            lower_offset if ok
            ok
          end
        end
      end
    end

    def reduce_group(places)
      group = ->(v) { v >= 0 && attempt(@best.each_index.map { |i| places.include?(i) ? v : @best[i] }) }
      group.call(0)
      base = @best[places.first]
      search { |k| group.call(base >> k) }
      [2,1].each { |step| search { |k| group.call(@best[places.first] - k*step) } }
    end

    def delete_spans
      repeat do
        k, previous = 0, nil
        while k < 2 * @best.size
          xs = @best.dup
          xs.delete_at(k/2)
          if xs.size >= @minimum
            attempt(xs)
          elsif previous != k/2
            previous = k/2
            raw(tape(xs))
          end
          k += 1
        end
      end
    end

    def duplicates
      return if @best.size < 2
      attempt([])
      repeat do
        snapshot = @best
        snapshot.uniq.each do |value|
          places = snapshot.each_index.select { |i| snapshot[i] == value }
          next if value.zero? || places.size < 2
          reduce_group(places)
          next unless places.size.between?(3,8)
          places.each do |skip|
            break unless places.all? { |i| @best[i] == value }
            reduce_group(places - [skip])
          end
        end
      end
    end

    def raw(ts)
      xs = []
      ts.each_with_index do |v,i|
        if i.odd?
          xs << (v == true ? 1 : v == false ? 0 : v)
        elsif xs.size >= @minimum && (v == 0 || !v)
          return attempt(xs)
        end
      end
      prefix = tape(xs)[0...-1]
      prefix << true if ts.length.odd?
      return if @seen.keys.any? { |seq| tape(seq).take(prefix.size) == prefix }
      return if @partials.any? { |path,_| path.size > prefix.size && path.take(prefix.size) == prefix }
      @partials[prefix] = true
      @evaluate.call(prefix, false, true)
    end

    # Locate adjacent occurrences of each typed window before checking
    # forced markers. Distinct cuts may exhaust the same partial tape.
    def repeat_cuts(ts)
      forced = ts.each_index.map { |i| i.even? && (i < 2*@minimum || i == 2*@maximum) }
      cuts = {}
      4.downto(1) do |width|
        last = {}
        ts.each_cons(width).with_index do |window, i|
          j = last[window]
          last[window] = i
          next unless j && i-j >= 2 && forced[j,width] == forced[i,width]
          cuts[[j,i]] = true
        end
      end
      cuts.keys.sort.reverse_each do |start, stop|
        current = tape(@best)
        raw(current.take(start) + current.drop(stop)) if stop <= current.size
      end
    end

    def chunks
      ts = tape(@best)
      n = ts.size
      [5,4,3,2,1].each { |k| (0..n-k).each { |i| raw(ts.take(i) + ts.drop(i+k)) } }
      [8,n-1].min.downto(1) do |k|
        (n-k-1).downto(0) do |i|
          shorter = ts.take(i) + ts.drop(i+k)
          raw(shorter)
          prev = ts[i-1]
          next if i.zero? || !prev || prev == 0
          shorter[i-1] = prev == true ? false : prev-1
          raw(shorter)
        end
      end
      repeat_cuts(ts)
      ts = tape(@best)
      k = ts.size
      while k > 0
        i = 0
        while i+k <= ts.size
          if !ts[i] || ts[i] == 0
            i += 1
            next
          end
          forced = i+k == ts.size && @best.size == @maximum
          forced ||= @minimum.times.any? { |j| (i...i+k).cover?(2*j) }
          unless forced
            raw(ts.each_index.map { |j| j < i || j >= i+k ? ts[j] : j.odd? ? 0 : false })
          end
          i += k
        end
        k >>= 1
      end
    end

    def two(i, x, j, y)
      xs = @best.dup
      xs[i], xs[j] = x, y
      attempt(xs)
    end

    def coordinated
      n = @best.size
      repeat do
        (1...[n,8].min).each do |gap|
          (n-gap-1).downto(0) do |i|
            j = i+gap
            total = @best[i]+@best[j]
            next if total <= @hi && two(i,0,j,total)
            left, right = 0, @best[i]
            while right-left > 1
              mid = (left+right)/2
              if total-mid <= @hi && two(i,mid,j,total-mid)
                right = mid
              else
                left = mid
              end
            end
          end
        end
      end
      n.times do |i|
        (i+1...[i+4,n].min).each do |j|
          x,y = @best[i],@best[j]
          search { |k| k <= [x,y].min && two(i,x-k,j,y-k) }
        end
      end
      return if n < @maximum && attempt(@best.take(n-1))

      # A gap of two reaches the next integer. Odd gaps reach a flag.
      (@fixed ? [2] : (1..3)).each do |gap|
        n.times do |i|
          return if gap == 1 && attempt(@best.take(i))
          a = @best[i]
          next if a.zero?
          [0,a-1].uniq.each do |v|
            if gap == 2
              next if i+1 >= n
              b = @best[i+1]
              two(i,v,i+1,b) if @fixed
              next if [1,2,4].any? { |k| b+k <= @hi && two(i,v,i+1,b+k) }
              k = 1
              while k <= [128,@hi].min
                two(i,v,i+1,k-1)
                two(i,v,i+1,k)
                k *= 2
              end
              two(i,v,i+1,@hi)
            else
              xs = @best.dup
              xs[i] = v
              attempt(xs) if gap == 1
              size = i+(gap+1)/2
              return if size < n && attempt(xs.take(size))
              if size == n && n < @maximum
                3.times { raw(tape(xs)[0...-1]+[true]) }
              end
            end
          end
        end
      end
    end

    def redistribute
      return coordinated if @best.size >= 2 && @best.sum > @hi
      if @best.size > 1
        repeat do
          (1...[@best.size,8].min).each do |gap|
            (@best.size-gap-1).downto(0) do |i|
              two(i,0,i+gap,@best[i]+@best[i+gap])
            end
          end
        end
      end
      attempt(@best[0...-1]) if @best.size > 1 && @best.size < @maximum
      (1...@best.size).each { |k| attempt(@best.take(k)) }
      [0,@best.last-1].uniq.each do |target|
        next if target < 0
        lowered = @best[0...-1] + [target]
        attempt(lowered)
        3.times { raw(tape(lowered)[0...-1] + [true]) } if @best.size < @maximum
      end
    end

    def probe
      @best.each_index do |i|
        neighbor(i, 1, :probe)
        replace(i, @hi > -@lo ? @hi : @lo, :probe)
      end
      if @maximum && !@best.empty? && @best.size < @maximum
        r = @stream.spawn.parameters
        extended = @best.dup
        q = 1 - 1.0 / (2 + [5, (@maximum-@minimum)/2.0].min)
        loop do
          extended << r.integer(0, @hi)
          if extended.size >= @maximum || (r.word & 255) < (256*(1-q)).to_i.clamp(1,255)
            attempt(extended, :continuation)
            break
          end
          if extended.size == @best.size+8
            @evaluate.call(tape(extended)[0...-1] + [true], false, true)
            break
          end
        end
      end
      @best.each_index { |i| (1..5).each { |d| neighbor(i,d); neighbor(i,-d) } }
    end

    def bisect
      repeat do
        @best.each_index do |i|
          a, b = 0, (@reflected ? 0 : @best[i])
          while b-a > 1
            mid = (a+b)/2
            replace(i,mid) ? b = mid : a = mid
          end
        end
      end
    end

    def scalar
      mutate = lambda do
        anchor = @best.first
        (1..5).each do |d|
          neighbor(0, d, :probe, anchor)
          neighbor(0, -d, :probe, anchor)
        end
      end
      individual = lambda do
        bisect
        x = @best.first
        replace(0, x - (x <=> 0), :inspect) unless x.zero?
      end
      shorten = lambda do
        neighbor(0, 1, :probe)
        replace(0, @hi > -@lo ? @hi : @lo, :probe)
      end
      # Bind deletion and individual minimization both bisect.
      passes = [-> { replace(0, 0) }, -> { replace(0, -@best.first) if @best.first.negative? },
                method(:binary), method(:bisect), individual, shorten, mutate]
      passes.insert(1, -> { delete_child(@depth) }) if @depth.positive?
      schedule(passes)
    end

    def schedule(passes)
      loop do
        improved, idle = passes.partition do |step|
          before = @best
          step.call
          before != @best
        end
        break if improved.empty?
        passes = improved + idle
      end
    end

    # A deletion that interrupts the callback does not enter the cache.
    # At a singleton level, deleting one node and each of the eight
    # descending chunk sizes all leave the same empty child.
    def delete_child(level)
      return if level.zero?
      9.times { @evaluate.call(nest([], level), false, true) }
    end

    # Sibling scheduling already handles the parent deletion pass.
    def reduce_leaf
      scalar
      tape(@best).first.children.first
    end

    def leaf_passes = scalar

    def descend(level)
      return leaf_passes if level == @depth
      schedule([-> { delete_child(level) },
                -> { @evaluate.call(nest([], level+1), false, true) },
                -> { repeat { descend(level+1) } }])
    end

    def run
      unless @maximum
        descend(0)
        return tape(@best)
      end
      @best.each_index { |i| replace(i, 0, :inspect) if @best[i] <= 10 } if @maximum
      attempt([0,0]) if @fixed
      early = after_delete = groups_first = false
      repeat do
        start = @best
        binary if early
        if @fixed
          duplicates
        elsif @maximum
          if groups_first
            duplicates
            delete_spans
            groups_first = false if @best.size < start.size
          else
            delete_spans
            before_groups = @best
            duplicates
            groups_first = @best.size == start.size && @best != before_groups
          end
        end
        binary if after_delete
        attempt(Array.new(@minimum, 0)) if @minimum.positive?
        repeat do
          @best.each_index do |i|
            replace(i, 0)
            replace(i, -@best[i]) if @best[i].negative?
          end
          break if @fixed
        end
        if @fixed
          @best.each_index { |i| replace(i,0) } if attempt(@best.sort)
          tail = @best.last
          unless @improvements >= 500 || @seen.each_key.any? { |xs| xs.first == tail }
            2.times { @evaluate.call([tail], false, true) }
          end
        elsif @best.size > 1
          attempt(@best.sort)
          chunks
        end
        before = @best
        binary unless early || after_delete
        after_delete = start.size > @best.size && @best.size == @minimum && @minimum > 1 && before != @best
        early = start.size == @best.size && @best.size > 1 && before != @best
        bisect
        lower_offset
        @fixed ? coordinated : redistribute unless @best.empty?
        probe
      end
      tape(@best)
    end
  end
end
