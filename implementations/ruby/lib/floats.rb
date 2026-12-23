# frozen_string_literal: true

module Hegel
  # The tape always holds a binary64 choice, even for a binary32 draw.
  # Distribution categories follow libhegel 0.53.8 (LICENSE.hegel).
  class FloatDistribution
    MASK = (1 << 52) - 1
    INF = Float::INFINITY
    MAX_SINGLE = (2.0**128 - 2.0**104)
    OVERFLOW_TIE = (2.0**128 - 2.0**103)
    attr_reader :constraints

    def bits(x, narrow = false)
      return [x].pack("G").unpack1("Q>") unless narrow
      # Ruby 3.4 pack("g") overflows as soon as the magnitude exceeds
      # MAX_SINGLE. Nearest-even rounding overflows only at the midpoint.
      if x.abs > MAX_SINGLE && x.abs < OVERFLOW_TIE
        return x.negative? ? 0xff7fffff : 0x7f7fffff
      end
      [x].pack("g").unpack1("N")
    end

    def real(x, narrow = false)
      narrow ? [x].pack("N").unpack1("g") : [x].pack("Q>").unpack1("G")
    end

    def successor(x)
      return @tiny if x.zero?
      return x if x == INF
      real(bits(x, @narrow) + (x < 0 ? -1 : 1), @narrow)
    end

    def neighbor(x)
      !@narrow && bits(x) == (1 << 63) ? 0.0 : successor(x)
    end

    def simplest_positive(a, b)
      return a unless a.finite?
      return a.ceil.to_f if a.ceil <= b
      l, h = bits(a), bits(b)
      h &= h - 1 while (h & MASK) != 0 && (h & (h - 1)) >= l
      real(h)
    end

    def initialize(width: 64, min_value: nil, max_value: nil, allow_nan: nil, allow_infinity: nil,
                   exclude_min: false, exclude_max: false, allow_subnormal: nil)
      raise Error, "unsupported float width" unless [32,64].include?(width)
      @narrow = width == 32
      @e, @m = @narrow ? [127,23] : [1023,52]
      @normal, @tiny = 2.0**(1-@e), 2.0**(1-@e-@m)
      @largest = @narrow ? real(0x7f7fffff, true) : Float::MAX
      raise Error, "cannot have allow_nan=true with min_value or max_value" if allow_nan && (min_value || max_value)
      if allow_infinity && min_value && max_value
        raise Error, "cannot have allow_infinity=true with both min_value and max_value"
      end
      @nan = allow_nan.nil? ? !min_value && !max_value : allow_nan
      @infinity = allow_infinity.nil? ? !min_value || !max_value : allow_infinity
      @lo, @hi = (min_value || -INF).to_f, (max_value || INF).to_f
      [@lo, @hi].each do |x|
        raise Error, "unrepresentable float bound" if x.nan? || real(bits(x, @narrow), @narrow) != x
      end
      raise Error, "empty float interval" if (exclude_min && @lo == INF) || (exclude_max && @hi == -INF)
      @lo = successor(@lo) if exclude_min
      @hi = -successor(-@hi) if exclude_max
      admits = @lo < @normal && @hi > -@normal
      raise Error, "bounds exclude all subnormal values" if allow_subnormal && !admits
      @snm = (allow_subnormal.nil? ? admits : allow_subnormal) ? @tiny : @normal
      if @lo > @hi || (@lo.zero? && @hi.zero? && bits(@lo) < bits(@hi))
        raise Error, "max_value < min_value"
      end
      @simplest = if @lo > 0
                    simplest_positive([@lo, @snm].max, @hi)
                  elsif @hi < 0
                    -simplest_positive([-@hi, @snm].max, -@lo)
                  elsif @hi.zero?
                    @hi
                  else
                    0.0
                  end
      raise Error, "empty float interval" unless valid?(@simplest)
      @constraints = {min_value: @lo, max_value: @hi, allow_nan: @nan,
                      allow_infinity: @infinity, smallest_nonzero_magnitude: @snm}
    end

    def valid?(x)
      return false unless x.is_a?(Float)
      return @nan if x.nan?
      return false if (!x.finite? && !@infinity) || x < @lo || x > @hi
      return bits(x).zero? ? bits(@hi) != (1 << 63) : !bits(@lo).zero? if x.zero?
      x.abs >= @snm
    end

    def project(x)
      return x unless @narrow && x.finite?
      rounded = real(bits(x,true),true)
      return rounded if rounded.finite?
      a, b = [@lo,-@largest].max, [@hi,@largest].min
      real(bits(a + (b-a) * ((bits(x) & MASK).to_f / MASK), true), true)
    end

    def pick(r, *xs)
      pool = xs.select { |x| valid?(x) }.uniq { |x| bits(x) }
      r.pick(pool) unless pool.empty?
    end

    def flip(r) = r.word[63] == 1

    def signed(r)
      sign = flip(r)
      [sign, !sign].each do |negative|
        a = [@snm, negative ? -@hi : @lo].max
        b = [Float::MAX, negative ? -@lo : @hi].min
        next if a > b
        v = yield(a,b)
        return negative ? -v : v if v
      end
      nil
    end

    def band(r, first, last)
      signed(r) do |a,b|
        l, h = bits([first,a].max), bits([last,b].min)
        next if l > h
        base = r.between64(l >> 52, h >> 52) << 52
        real(r.between64([l,base].max, [h,base + MASK].min))
      end
    end

    def integral(r, half)
      signed(r) do |a,b|
        shift = half ? 0.5 : 0.0
        l = [half ? 0 : 1, (a-shift).ceil].max
        h = [half ? (1 << @m)-1 : 1 << (@m+1), (b-shift).floor].min
        next if l > h
        base = 1 << (l.bit_length + r.index(h.bit_length - l.bit_length + 1))
        r.between64([l,base >> 1].max, [h,base-1].min) + shift
      end
    end

    def edge(r, near_one)
      signed(r) do |a,b|
        l, h = bits(a,@narrow), bits([b,@largest].min,@narrow)
        if near_one
          one = bits(1.0,@narrow)
          span = 1 << (@m-1-r.index(@m))
          sides = [[one,one+span-1], [one-2*span+1,one-1]]
          sides.reverse! if flip(r)
          side = sides.find { |x,y| [l,x].max <= [h,y].min }
          real(r.between64([l,side[0]].max, [h,side[1]].min), @narrow) if side
        else
          first, last = [1,(l+(1 << @m)-1) >> @m].max, h >> @m
          next if first > last
          v = r.between64(first,last) << @m
          real(v - (flip(r) && v > l ? 1 : 0), @narrow)
        end
      end
    end

    def fraction(r)
      decimal = flip(r)
      q = decimal ? 10**(1 + r.index(8)) : 2*r.between64(1,500)+1
      n = r.between64(1, decimal ? 100*q : 300)
      n += 1 if n % (decimal ? 5 : q) == 0
      x = (flip(r) ? -n : n).to_f / q
      return x if valid?(x)
      return -x if valid?(-x)
      return unless (@hi-@lo).finite?
      d = 2*r.between64(1,500)+1
      @lo + (@hi-@lo) * (r.between64(1,d-1).to_f / d)
    end

    def category(r, i)
      case i
      when 0 then pick(r, @lo, @hi, neighbor(@lo), @lo+1, @hi-1, -neighbor(-@hi))
      when 1 then band(r, @normal, 0.1.prev_float)
      when 2 then band(r, @tiny, @normal-@tiny)
      when 3 then edge(r, true)
      when 4,5 then integral(r, i == 5)
      when 6 then band(r, 2.0**@e, @largest)
      when 7,8
        k = i == 7 ? (1+@e)/2 : (1-@e)/2
        band(r, 2.0**(k-(i == 7 ? 1 : 2)), (2.0**(k+1)).prev_float)
      when 9
        if @nan
          sign = flip(r) ? 1 << 63 : 0
          real(sign | 0x7ff0000000000000 | (flip(r) ? 1 << 51 : r.between64(1,MASK)))
        end
      when 10 then pick(r, INF, -INF)
      when 11 then pick(r, @largest, -@largest)
      when 12 then pick(r, 2.0**(@m+1), -(2.0**(@m+1)))
      when 13 then pick(r, 0.0, -0.0)
      when 14 then edge(r, false)
      when 15 then fraction(r)
      end
    end

    def sample(r)
      return @simplest unless r
      u, total = r.unit, 0.0
      r.floats.each_with_index do |weight,i|
        total += weight
        next if u >= total
        x = category(r,i)
        return x if valid?(x)
        break
      end
      if flip(r)
        x = band(r,@snm,Float::MAX)
        return x if x
      end
      t = r.unit
      x = [@lo,-Float::MAX].max * (1-t) + [@hi,Float::MAX].min * t
      valid?(x) ? x : @simplest
    end
  end

  class TestCase
    def float(spec)
      x = prefix
      unless spec.valid?(x)
        raise ReproductionMismatch, "invalid float choice" if @tape && !@rng
        x = spec.sample(@rng)
      end
      @nodes << {type: "float", value: x, constraints: spec.constraints, was_forced: false}
      spec.project(x)
    end
  end

  module Builders
    def floats(**options)
      spec = nil
      Generator.new(:float) { |tc| tc.float(spec ||= FloatDistribution.new(**options)) }
    end
  end
end
