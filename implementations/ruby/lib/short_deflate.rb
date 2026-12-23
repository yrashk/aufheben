# frozen_string_literal: true
# Short V1 bodies follow miniz_oxide 0.8.9 (LICENSE.miniz) and RFC 1951.
require "zlib"

module Hegel
  module ShortDeflate
    module_function
    LENGTHS = [3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258].freeze
    DISTANCES = [1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145].freeze
    ORDER = [16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15].freeze

    def widths(symbols, minimum, limit = 15)
      result = Array.new([minimum, (symbols.max || 0)+1].max, 0)
      frequency = symbols.tally
      queue = frequency.map { |v,w| [w,v,[v]] }
      serial = result.length
      result[queue.first[1]] = 1 if queue.length == 1
      while queue.length > 1
        queue.sort!
        a,b = queue.shift(2)
        leaves = a[2] + b[2]
        leaves.each { |i| result[i] += 1 }
        queue << [a[0]+b[0], serial, leaves]
        serial += 1
      end
      return result if result.max <= limit

      # Count occupied slots at the deepest allowed level. Splitting a
      # shorter code lets us retire one excess slot without losing a symbol.
      counts = Array.new(limit + 1, 0)
      result.each { |w| counts[[w, limit].min] += 1 if w.positive? }
      occupied = counts.each_index.sum { |w| counts[w] << (limit - w) }
      (occupied - (1 << limit)).times do
        counts[limit] -= 1
        w = (limit - 1).downto(1).find { |i| counts[i].positive? }
        counts[w] -= 1
        counts[w + 1] += 2
      end
      ranked = frequency.keys.sort_by { |symbol| [frequency[symbol], symbol] }
      counts.each_with_index { |n, w| n.times { result[ranked.pop] = w } }
      result
    end

    def codes(sizes)
      table = Array.new(sizes.length)
      code = 0
      1.upto(sizes.max) do |w|
        code <<= 1
        sizes.each_with_index do |size,i|
          next unless size == w
          table[i] = [w.times.reduce(0) { |x,j| 2*x + code[j] }, w]
          code += 1
        end
      end
      table
    end

    def runs(sizes)
      packed = []
      sizes.chunk(&:itself).each do |w,group|
        n = group.length
        if w > 0
          packed << [w,0,0]
          n -= 1
        end
        while n >= 3
          k = [n, w > 0 ? 6 : 138].min
          packed << (w > 0 ? [16,k-3,2] : k <= 10 ? [17,k-3,3] : [18,k-11,7])
          n -= k
        end
        n.times { packed << [w,0,0] }
      end
      packed
    end

    def chain(data)
      heads = Hash.new(0)
      prior = Array.new(data.length, 0)
      1.upto(data.length-3) do |i|
        key = ((data[i] << 10) ^ (data[i+1] << 5) ^ data[i+2]) & 32767
        prior[i] = heads[key]
        heads[key] = i
      end
      prior
    end

    def longest(data, prior, i, length = 2)
      limit = [258, data.length-i].min
      distance = 0
      j = i
      # A two-byte suffix hit uses the remainder of the probe group.
      (length < 32 ? 43 : 11).times do
        break if length >= limit
        hit = 3.times.any? do
          j = prior[j]
          return [length, distance] if j.zero?
          data[i+length-1] == data[j+length-1] && data[i+length] == data[j+length]
        end
        next unless hit
        k = 0
        k += 1 while k < limit && data[i+k] == data[j+k]
        length, distance = k, i-j if k > length
      end
      [length,distance]
    end

    def encode(raw)
      return Zlib::Deflate.deflate(raw, 6) if raw.bytesize > 8192
      data = raw.bytes
      prior = chain(data)
      items = []
      i = 0
      while i < data.length
        n,d = longest(data,prior,i)
        while d > 0 && n < 128
          longer,offset = longest(data,prior,i+1,n)
          break if offset.zero?
          items << [data[i],0,0]
          i += 1
          n,d = longer,offset
        end
        if d.zero?
          items << [data[i],0,0]
          i += 1
        else
          items << [257 + LENGTHS.rindex { |v| v <= n },n,d]
          i += n
        end
      end
      items << [256,0,0]
      output = +"\x78\x9c".b
      pending = used = 0
      emit = lambda do |x,w|
        pending |= x << used
        used += w
        while used >= 8
          output << (pending & 255)
          pending >>= 8
          used -= 8
        end
      end
      if data.length < 48
        emit.call(3,3)
        lit = [8]*144 + [9]*112 + [7]*24 + [8]*8
        dist = [5]*32
      else
        lit = widths(items.map(&:first),257)
        dist = widths(items.filter_map { |_,_,d| DISTANCES.rindex { |v| v <= d } if d > 0 },1)
        packed = runs(lit + dist)
        sizes = widths(packed.map(&:first), 19, 7)
        table = codes(sizes)
        count = [4, 1 + ORDER.rindex { |v| sizes[v] > 0 }].max
        emit.call(5,3)
        emit.call(lit.size-257,5)
        emit.call(dist.size-1,5)
        emit.call(count-4,4)
        ORDER.take(count).each { |v| emit.call(sizes[v],3) }
        packed.each do |v,x,w|
          emit.call(*table[v])
          emit.call(x,w)
        end
      end
      literals, offsets = codes(lit), codes(dist)
      items.each do |v,n,d|
        emit.call(*literals[v])
        next if d.zero?
        i = v-257
        j = DISTANCES.rindex { |base| base <= d }
        emit.call(n-LENGTHS[i],i == 28 ? 0 : [0,i/4-1].max)
        emit.call(*offsets[j])
        emit.call(d-DISTANCES[j],[0,j/2-1].max)
      end
      output << pending if used > 0
      output << [Zlib.adler32(raw)].pack("N")
    end
  end
end
