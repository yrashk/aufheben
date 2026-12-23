# frozen_string_literal: true
require "zlib"
require_relative "short_deflate"
require_relative "stream"

module Hegel
  class Error < StandardError; end
  class ReproductionMismatch < Error; end
  class ClosedTestCase < Error; end
  class Rejected < Exception; end
  class Interrupted < Exception; end

  module Blob
    module_function

    def encode(values, compress: true)
      data = append_records(+"\x00".b, values)
      if compress && data.bytesize-1 <= (64 << 20)
        packed = ShortDeflate.encode(data.byteslice(1..))
        data = "\x01".b + packed if packed.bytesize < data.bytesize-1
      end
      [data].pack("m0")
    end

    def append_records(data, values)
      data << [values.size].pack("V")
      values.each do |x|
        case x
        when Integer
          n = x.bit_length / 8 + 1
          data << [0, 10, n].pack("CCV")
          n.times { |i| data << ((x >> (8 * i)) & 255) }
        when CloneRecord then append_records(data << 5, x.children)
        when Float then data << [2, x].pack("CE")
        when RawText then data << [4, x.data.bytesize / 4].pack("CV") << x.data
        when String
          if x.encoding == Encoding::BINARY
            data << [3, x.bytesize].pack("CV") << x
          else
            data << [4, x.length].pack("CV") << x.codepoints.pack("V*")
          end
        when true, false
          data << 1 << (x ? 1 : 0)
        else
          raise Error, "unsupported replay type"
        end
      end
      data
    end

    def decode(blob)
      raw = blob.unpack1("m0")
      raise ArgumentError unless [raw].pack("m0") == blob
      if raw.getbyte(0) == 1
        compressed = raw.byteslice(1..)
        stream = Zlib::Inflate.new
        begin
          raw = "\0".b
          stream.inflate(compressed) do |chunk|
            raise ArgumentError if raw.bytesize + chunk.bytesize > (64 << 20)
            raw << chunk
          end
          raise ArgumentError unless stream.finished?
        ensure
          stream.close
        end
      end
      raise ArgumentError unless raw.bytesize >= 5 && raw.getbyte(0).zero?
      records(raw, 1, 0).first
    rescue ArgumentError, RangeError, Zlib::Error
      raise Error, "reproduction run failed: blob could not be decoded"
    end

    CloneRecord = Struct.new(:children)
    # A complete V1 field may be unused even if it contains non-scalars.
    # Keep it distinct from Strings so neither text nor bytes can consume it.
    RawText = Struct.new(:data)

    def records(raw, pos, depth)
      raise ArgumentError if depth > 100 || pos+4 > raw.bytesize
      count = raw.unpack1("V", offset: pos)
      pos += 4
      values = []
      count.times do
        tag, sub = raw.getbyte(pos), raw.getbyte(pos + 1)
        pos += 2
        if tag == 1 && sub
          values << !sub.zero?
        elsif tag == 5
          children, pos = records(raw, pos-1, depth+1)
          values << CloneRecord.new(children)
        elsif tag == 2
          raise ArgumentError if pos+7 > raw.bytesize
          values << raw.unpack1("E", offset: pos-1)
          pos += 7
        elsif tag == 3 || tag == 4
          n = raw.unpack1("V", offset: pos - 1)
          pos += 3
          raise ArgumentError unless n
          size = tag == 3 ? n : 4 * n
          raise ArgumentError if pos + size > raw.bytesize
          value = raw.byteslice(pos, size)
          if tag == 4
            points = value.unpack("V*")
            value = if points.any? { |c| c > 0x10ffff || c.between?(0xd800, 0xdfff) }
              RawText.new(value)
            else
              points.pack("U*")
            end
          end
          values << value
          pos += size
        elsif tag == 0 && sub && sub <= 10
          if sub == 10
            n = raw.unpack1("V", offset: pos)
            pos += 4
          else
            n = 1 << (sub % 5)
          end
          raise ArgumentError unless n && pos + n <= raw.bytesize
          negative = n.positive? && (sub < 5 || sub == 10) && raw.getbyte(pos + n - 1) >= 128
          x = negative ? -1 : 0
          (n-1).downto(0) { |i| x = (x << 8) | raw.getbyte(pos + i) }
          pos += n
          values << x
        else
          raise ArgumentError
        end
      end
      [values, pos]
    rescue ArgumentError, RangeError, Zlib::Error
      raise Error, "reproduction run failed: blob could not be decoded"
    end
  end

  class Generator
    attr_reader :label
    def initialize(label, &draw)
      @label, @draw = label, draw
    end

    def do_draw(tc) = @draw.call(tc)
    def map(&transform) = Generator.new(:map) { |tc| transform.call(tc.generate(self)) }
    def flat_map(&next_gen) = Generator.new(:flatmap) { |tc| tc.generate(next_gen.call(tc.generate(self))) }

    def filter(&predicate)
      Generator.new(:filter) do |tc|
        attempt = 3.times.lazy.map { tc.span(:attempt) { tc.generate(self) } }
        attempt.find(-> { raise Interrupted }, &predicate)
      end
    end
  end

  module Builders
    def integers(min_value: nil, max_value: nil)
      lo, hi = min_value || -2**63, max_value || 2**63-1
      Generator.new(:integer) do |tc|
        raise Error, "integers: max_value < min_value" if hi < lo
        tc.integer(lo, hi)
      end
    end

    def booleans(p: 0.5)
      Generator.new(:boolean) do |tc|
        raise Error, "p must be between 0 and 1" unless p.between?(0,1)
        tc.span(:bool) { tc.boolean(p.to_f, p == 0 ? false : p == 1 ? true : nil) }
      end
    end

    def arrays(elements, min_size: 0, max_size: nil, unique: false)
      high = max_size || (min_size > 100 ? min_size + 100 : 100)
      Generator.new([unique ? :unique : :list, elements.label, min_size, high]) do |tc|
        raise Error, "min_size must not be negative" if min_size < 0
        raise Error, "max_size < min_size" if high < min_size
        xs = []
        rejected = 0
        loop do
          stop = rejected > [3, 2*xs.size].max
          raise Interrupted if stop && xs.size < min_size
          break unless tc.more(min_size, high, xs.size, stop)
          x = tc.generate(elements)
          unique && xs.include?(x) ? rejected += 1 : xs << x
        end
        xs
      end
    end

    def just(x) = Generator.new(:constant) { x }
    def sampled_from(xs)
      values = xs.to_a
      Generator.new(:sample) do |tc|
        raise Error, "collection must not be empty" if values.empty?
        values.fetch(tc.integer(0, values.size - 1))
      end
    end
    def tuples(*gens) = Generator.new([:tuple, gens.map(&:label)]) { |tc| gens.map { |g| tc.generate(g) } }
    def one_of(*gens)
      Generator.new([:branch, gens.map(&:label)]) do |tc|
        tc.generate(gens.fetch(tc.integer(0, gens.size - 1)))
      end
    end
  end

  class TestCase
    attr_reader :nodes, :drawn_values, :spans, :root

    # The portable Python oracle labels the direct and primitive spans.
    CHILD_LABELS = {
      integer: %w[12151622342271564127 4292566895643532246],
      boolean: %w[11831254163728645249 14264759746430117512]
    }.freeze

    def initialize(rng = nil, tape = nil, depth: 0, log: [], child_spans: [], choice_limit: nil, replaying: false)
      @replaying = replaying
      @choice_limit = choice_limit
      @depth, @child_spans, @children = depth, child_spans, {}
      @rng, @tape = depth.zero? ? rng&.parameters : rng, tape
      @nodes, @drawn_values, @spans = [], log, {}
    end

    def integer_siblings?
      @children.size == 2 && !@interleaved && @nodes.size == 2 &&
        @children.values.all? { |tc| tc.nodes.size == 1 && tc.nodes.first[:type] == "integer" }
    end

    def branch
      raise ClosedTestCase if @closed
      raise Interrupted if @depth >= 100
      record = prefix
      if !record.nil? && !record.is_a?(Blob::CloneRecord)
        raise ReproductionMismatch, "expected clone record"
      end
      spans = []
      child = TestCase.new(@rng&.branch, record&.children, depth: @depth+1, replaying: @replaying,
                           log: @drawn_values, child_spans: spans)
      @interleaved = true unless @drawn_values.empty?
      @children[@nodes.length] = child
      @nodes << {type: "clone", value: child.nodes, was_forced: false, constraints: {spans: spans}}
      child
    end

    def close
      @closed = true
      @children.each_value(&:close)
    end

    def values
      @nodes.each_with_index.map do |node,i|
        @children.key?(i) ? Blob::CloneRecord.new(@children[i].values) : node[:value]
      end
    end

    # Each stream owns its cursor. A final callback may stop before any
    # branch has consumed all its records, even when siblings kept drawing.
    def replay_prefix
      xs = normalize_forced_slots(@tape.first(@nodes.size))
      @children.each { |i, child| xs[i] = Blob::CloneRecord.new(child.replay_prefix) }
      xs
    end

    def assume(condition) = (reject unless condition)
    def reject = raise Rejected

    def span(label)
      start = @nodes.length
      pair = [start, nil]
      (@spans[label] ||= []) << pair
      yield
    ensure
      pair[1] = @nodes.length
      if @depth.positive? && (labels = CHILD_LABELS[label])
        labels.each { |id| @child_spans << [id, start, @nodes.length, false] }
      end
    end

    def snapshot(value)
      case value
      when Array then value.map { |x| snapshot(x) }.freeze
      when Hash then value.transform_values { |v| snapshot(v) }.freeze
      when String then value.dup.freeze
      else value
      end
    end

    def draw(generator, label: nil)
      raise ClosedTestCase if @closed
      @root ||= generator.label
      x = generate(generator)
      @drawn_values << snapshot(x)
      x
    end

    def generate(generator)
      label = generator.label
      # Collection size bounds constrain draws but do not identify a span.
      label = label.take(2) if label.is_a?(Array) && [:list, :unique].include?(label.first)
      span(label) { generator.do_draw(self) }
    end

    def prefix
      raise Interrupted if @choice_limit && @nodes.size >= @choice_limit
      if @tape && !@rng && @nodes.size >= @tape.size
        raise ReproductionMismatch, "reproduction overran while drawing values"
      end
      @tape&.fetch(@nodes.size, nil)
    end

    def integer(lo, hi, dependent: false)
      span(:int) { raw_integer(lo, hi, dependent:) }
    end

    # Built-in generators consume primitive choices without introducing
    # individually mutable integer spans.
    def raw_integer(lo, hi, dependent: false)
      center = 0.clamp(lo, hi)
      x = prefix
      if x.nil?
        x = @rng ? @rng.integer(lo,hi) : center
      elsif !x.is_a?(Integer) || !x.between?(lo,hi)
        raise ReproductionMismatch, "invalid integer" unless @rng
        x = dependent ? center : center < hi ? center + 1 : [lo, center - 1].max
      end
      @nodes << {type: "integer", value: x, was_forced: false,
                 constraints: {min_value: lo, max_value: hi, weights: nil, shrink_towards: 0}}
      x
    end

    def boolean(p, forced = nil, collection: false)
      v = prefix
      x = if !forced.nil?
            forced
          elsif !v.nil?
            v != false
          elsif !@rng
            false
          elsif collection
            (@rng.word & 255) >= (256 * (1-p)).to_i.clamp(1,255)
          else
            @rng.word < (p * (1 << 64)).to_i
          end
      @nodes << {type: "boolean", value: x, was_forced: !forced.nil?, constraints: {p: p}}
      x
    end

    def more(lo, hi, size, stop = false)
      return size < lo if lo == hi
      q = 1 - 1.0 / (2 + [[lo, 5].max, (hi-lo)/2.0].min)
      forced = stop || size >= hi ? false : size < lo ? true : nil
      return forced_decision(q, forced) if @replaying && !forced.nil?
      boolean(q, forced, collection: true)
    end

    # Laziness keeps proposal choices interleaved with case-stream creation.
    def proposals(stream, seen)
      groups = @spans.values.map { |g| g.uniq.sort }.select { |g| g.size > 1 }
      xs = values
      Enumerator.new do |out|
        next if groups.empty?
        5.times do
          group = stream.pick(groups)
          i, j = stream.index(group.size), stream.index(group.size - 1)
          j += 1 if j >= i
          (a,b),(c,d) = group.values_at(*[i,j].sort)
          next if a == b || c == d || @nodes[a][:constraints] != @nodes[c][:constraints]
          candidate = if d <= b
                        xs[...c] + xs[a..]
                      else
                        src = stream.word[63] == 1 ? xs[a...b] : xs[c...d]
                        xs[...a] + src + xs[b...c] + src + xs[d..]
                      end
          out << candidate unless seen.key?(candidate)
        end
      end
    end
  end
end
