# frozen_string_literal: true

module Hegel
  # A pair of integer choices in one nested stream. Work in distances
  # from the simplest legal value, restoring the offset on every replay.
  class BranchPair < Shrink
    def self.supported?(nodes)
      return false unless nodes.size == 2 && nodes.all? { |n| n[:type] == "integer" }
      a, b = nodes.map { |n| n[:constraints] }
      a == b || (a[:min_value].zero? && b[:min_value].zero?)
    end

    def initialize(nodes, depth, stream, &evaluate)
      lo, hi = nodes.first[:constraints].values_at(:min_value, :max_value)
      super(nodes.map { |n| n[:value] }, lo, hi, nil, stream, 2, depth:, &evaluate)
      @second = @origin.zero? ? nodes.last[:constraints][:max_value] : @hi
      @paired = [-@lo, @hi].min
    end

    def tape(xs)
      nest(xs.map { |x| @reflected ? @origin-x : @origin+x }, @depth)
    end

    def limit(i) = i.zero? ? @hi : @second

    def attempt(xs, mode = :reduce)
      return false unless xs.size == 2 && xs.each_index.all? { |i| xs[i].between?(@lo, limit(i)) }
      super
    end

    def replace(i, value, mode = :reduce)
      return true if @best[i] == value
      attempt(i.zero? ? [value, @best.last] : [@best.first, value], mode)
    end

    def position(x) = x.abs <= @paired ? rank(x) : x.abs + @paired

    def at(index)
      return index.odd? ? (index+1)/2 : -(index/2) if index <= 2*@paired
      @lo.zero? || @hi > -@lo ? index-@paired : @paired-index
    end

    def neighbor(i, delta, mode = :probe, anchor = @best[i])
      j = position(anchor) + delta
      replace(i, at(j), mode) if j.between?(0, limit(i)-@lo)
    end

    def lower_offset
      return unless @changed.size == 2 && @best.none?(&:zero?)
      base = @best
      offset = base.map(&:abs).min
      (@lo.negative? ? [1,-1] : [1]).each do |sign|
        search do |k|
          k <= offset && attempt(base.map { |v| sign * (v - (v <=> 0)*k) })
        end
      end
      @changed.clear
      @checkpoint = @best
    end

    def reduce_group(_places)
      attempt([0,0])
      x = @best.first
      direction = x.negative? ? -1 : 1
      search { |k| attempt([direction * (x.abs >> k)] * 2) }
      [2,1].each do |step|
        search { |k| attempt([@best.first - direction*k*step] * 2) } unless @best.first.zero?
      end
    end

    def trivial
      repeat { 2.times { |i| replace(i, 0) } }
    end

    def reorder
      x, y = @best
      return if rank(y) >= rank(x)
      if x <= @second
        attempt([y,x])
      else
        # The outer draw and primitive spans both visit the invalid donor.
        2.times { break if attempt([y, [1,@second].min], :continuation) }
      end
    end

    def cut(prefix)
      prefix = [[1,@hi].min] if !prefix.empty? && prefix.first > @hi
      @evaluate.call(tape(prefix), false, true)
    end

    def deletions
      cut([])
      cut(@best.drop(1))
      cut(@best.take(1))
      8.downto(1) { |width| cut(@best.drop(width)) }
    end

    def transfer
      repeat do
        x, y = @best
        return if x.zero? || attempt([0, x+y])
        low, high = 0, x.abs
        while high-low > 1
          mid = (high+low)/2
          value = x.negative? ? -mid : mid
          attempt([value, x+y-value]) ? high = mid : low = mid
        end
      end
    end

    def together
      x, y = @best
      direction = x.negative? ? 1 : -1
      search { |k| k <= x.abs && attempt([x+direction*k, y+direction*k]) }
    end

    def bump
      x, y = @best
      j = position(x)
      return if j.zero?
      attempt([-x,-y]) if x.negative?
      [0, at(j-1)].uniq.each do |a|
        attempt([a,y])
        attempt([a,0])
        next if [1,2,4].any? do |k|
          b = position(y)+k
          b <= @second-@lo && attempt([a,at(b)])
        end
        k = 1
        while k <= 128 && k <= @second-@lo
          attempt([a,at(k-1)])
          attempt([a,at(k)])
          k *= 2
        end
        attempt([a,at(@second-@lo)])
      end
    end

    def shorten
      2.times do |i|
        neighbor(i, 1)
        replace(i, at(limit(i)-@lo), :probe)
      end
    end

    def mutate
      @best.each_with_index do |anchor,i|
        (1..5).each do |delta|
          neighbor(i, delta, :probe, anchor)
          neighbor(i, -delta, :probe, anchor)
        end
      end
    end

    def zero
      attempt([0,0])
      trivial
    end

    def signs
      2.times do |i|
        replace(i, 0)
        replace(i, -@best[i]) if @best[i].negative?
      end
    end

    def leaf_passes
      schedule(%i[duplicates trivial reorder deletions zero signs binary bisect
                  lower_offset transfer together bump shorten mutate].map { |pass| method(pass) })
    end
  end
end
