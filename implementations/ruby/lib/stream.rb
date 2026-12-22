# frozen_string_literal: true

# SplitMix64 seed expansion, xoshiro256++ and Hegel's per-case distributions.
# Adapted from libhegel 0.53.8, see LICENSE.hegel.
module Hegel
  class Stream
    MASK = (1 << 64) - 1
    attr_reader :floats

    def self.seeded(seed)
      raise ArgumentError, "expected a u64 seed" unless seed.is_a?(Integer) && seed.between?(0, MASK)
      new((1..4).map do |i|
        x = (seed + i * 0x9e3779b97f4a7c15) & MASK
        x = ((x ^ (x >> 30)) * 0xbf58476d1ce4e5b9) & MASK
        x = ((x ^ (x >> 27)) * 0x94d049bb133111eb) & MASK
        x ^ (x >> 31)
      end)
    end

    def initialize(words, ints = nil, floats = nil)
      @ints, @floats = ints, floats
      @a, @b, @c, @d = words
    end

    def rotate(v, n) = ((v << n) | (v >> (64 - n))) & MASK

    def word
      out = (@a + rotate((@a + @d) & MASK, 23)) & MASK
      t = (@b << 17) & MASK
      @c ^= @a
      @d ^= @b
      @b ^= @c
      @a ^= @d
      @c ^= t
      @d = rotate(@d, 45)
      out
    end

    def spawn = Stream.new(Array.new(4) { word })
    def branch = Stream.new(Array.new(4) { word }, @ints, @floats)
    def unit = (word >> 11).fdiv(1 << 53)
    def pick(pool) = pool[index(pool.length)]

    def between64(a,b)
      n = b-a+1
      hi, lo = (word * n).divmod(1 << 64)
      hi += (lo + ((word * n) >> 64)) >> 64 if lo > (1 << 64) - n
      a + hi
    end

    def index(n)
      high, low = (n * (word >> 32)).divmod(1 << 32)
      high += (low + ((n * (word >> 32)) >> 32)) >> 32 if low > (1 << 32) - n
      high
    end

    def gamma(a)
      return gamma(a + 1) * unit**(1.0 / a) if a < 1
      d = a - 1.0 / 3
      c = 1 / Math.sqrt(9 * d)
      loop do
        x = Math.sqrt(-2 * Math.log(1 - unit)) * Math.cos(2 * Math::PI * unit)
        t = 1 + c * x
        next if t <= 0
        v = t * t * t
        u = unit
        return d * v if u < 1 - 0.0331*x*x*x*x || Math.log(u) < 0.5*x*x + d*(1-v+Math.log(v))
      end
    end

    def weights(shapes)
      values = shapes.map { |a| gamma(a) }
      total = values.reduce(0.0, :+)
      values.map { |x| x / total }
    end

    def parameters
      @ints = weights([0.08, 0.8, 0.12, 2.2])
      @floats = weights([0.25]*9 + [0.125]*5 + [0.25]*2 + [4.0])
      self
    end

    SPECIAL = begin
      a = (0..8).to_a + (4..13).flat_map { |i| [2**i-1, 2**i] }
      (a + a.map(&:-@) + [15,31,63].flat_map { |i| [-2**i, 2**i-1] }).uniq.sort.freeze
    end
    DIFFUSE = begin
      bases = (16..65).map { |i| 2**i } + (5..19).map { |i| 10**i } +
              (9..20).map { |i| (1..i).reduce(:*) } +
              [510510, 6469693230, 304250263527210, 32589158477190044730]
      bases.flat_map { |x| [x-1,x,x+1,-x+1,-x,-x-1] }.uniq.sort.freeze
    end

    def self.outer(x)
      z = Math.log2(1.0 + x.abs) / 13
      0.5 + (x.negative? ? -0.5 : 0.5) * (z / Math.sqrt(2 + z*z))
    end

    RIGHT = outer(256)
    DENSITY = 0.35355339059327423 * (1 + (Math.log2(257)/13)**2 / 2)**-1.5 / (13 * 257 * Math.log(2))
    ALPHA = 1 / (512 * DENSITY + (1 - (RIGHT - outer(-256))))
    BETA = ALPHA * DENSITY * 512
    EDGE = ALPHA * outer(-256)

    def cdf(x)
      return ALPHA * Stream.outer(x) if x < -256
      return EDGE + BETA * ((x + 256) / 512.0) if x <= 256
      EDGE + BETA + ALPHA * (Stream.outer(x) - RIGHT)
    end

    def inverse(u)
      return -256 + 512 * ((u - EDGE) / BETA) if u > EDGE && u < EDGE + BETA
      p = u <= EDGE ? u / ALPHA : RIGHT + (u - EDGE - BETA) / ALPHA
      y = 13 * ((2*p - 1) / Math.sqrt(2*p*(1-p)))
      (y.negative? ? -1 : 1) * tail_expm1(y.abs * Math.log(2))
    end

    # SunPro expm1 range reduction for positive tails. See LICENSE.expm1.
    def tail_expm1(v)
      k = (v * 1.4426950408889634).round
      hi = v - k * 0.6931471803691238
      lo = k * 1.9082149292705877e-10
      x = hi - lo
      c = hi - x - lo
      h = 0.5*x*x
      poly = [-2.0109921818362437e-7, 4.008217827329362e-6, -7.936507578674879e-5,
              0.0015873015872548146, -0.03333333333333313, 1.0].reduce { |p,a| a + h*p }
      t = 3.0 - poly*0.5*x
      e = x*(h*((poly-t)/(6.0-x*t))-c)-c-h
      scale = 2.0**k
      return (x-e+1.0)*scale-1.0 if k > 56
      return (x-e+(1.0-1.0/scale))*scale if k < 20
      (x-(e+1.0/scale)+1.0)*scale
    end

    def large(lo, hi)
      center = 0.clamp(lo, hi)
      below, above = center-lo, hi-center
      span = [below, above].max
      a = cdf(-0.5)
      b = cdf([span.to_f, Float::MAX].min + 0.5)
      width = [span.bit_length, inverse(a + unit*(b-a)).round.bit_length].min
      magnitude = 0
      if width.positive?
        floor = 1 << (width - 1)
        room = [floor - 1, span - floor].min
        bits = room.bit_length
        loop do
          value = 0
          (0...bits).step(8) { |i| value |= ((word >> 32) & 255) << i }
          value &= (1 << bits) - 1
          next if value > room
          magnitude = floor + value
          break
        end
      end
      return center - magnitude if magnitude <= below && (magnitude > above || word[63] == 1)
      center + magnitude
    end

    def integer(lo, hi)
      return lo if lo == hi
      wide = lo < -(1 << 127) || hi >= (1 << 127)
      u = unit
      edge, special, diffuse = @ints
      if !wide && hi - lo < 256
        if u < 0.5
          pool = ([lo,hi] + SPECIAL.select { |x| x.between?(lo,hi) } +
                  DIFFUSE.select { |x| x.between?(lo,hi) }).uniq.sort
          return pick(pool) if u < pool.size * 0.01
        end
      else
        return pick([lo,hi,lo+1,hi-1].uniq) if u < edge
        if u < edge + special
          pool = SPECIAL.select { |x| x.between?(lo,hi) }
          return pick(pool) unless pool.empty?
        end
        if u < edge + special + diffuse
          pool = wide ? (1..[128,(hi-lo).bit_length].min).flat_map { |i| [-2**i,2**i] }.sort : DIFFUSE
          pool = pool.select { |x| x.between?(lo,hi) }
          return pick(pool) unless pool.empty?
        end
        return large(lo,hi) if wide
      end
      a, b = cdf(lo - 0.5), cdf(hi + 0.5)
      if b - a < 1e-13
        n = hi - lo + 1
        product = -> { (word | (word << 64)) * n }
        upper, lower = product.call.divmod(1 << 128)
        upper += (lower + (product.call >> 128)) >> 128 if lower > (1 << 128) - n
        return lo + upper
      end
      inverse(a + unit * (b-a)).round.clamp(lo,hi)
    end
  end
end
