# frozen_string_literal: true
require "json"
require_relative "lib/engine"
require_relative "lib/addresses"

module Portable
  extend Hegel::Builders
  class Failure < StandardError; end
  module_function

  def encode(x)
    case x
    when Float
      bits = [x].pack("G").unpack1("Q>")
      x.finite? && bits != 1 << 63 ? x : ["float", encode(bits)]
    when String then x.encoding == Encoding::BINARY ? ["bytes", [x].pack("m0")] : x
    when Integer then x.abs >= 2**63 ? ["integer", x.to_s] : x
    when Array then x.map { |v| encode(v) }
    when Hash then x.transform_values { |v| encode(v) }
    else x
    end
  end

  def decode(x)
    case x
    when Array
      if x.length == 2 && x.first == "integer"
        n = Integer(x.last, 10)
        raise ArgumentError, "invalid integer tag" unless encode(n) == x
        return n
      end
      x.map { |v| decode(v) }
    when Hash then x.transform_values { |v| decode(v) }
    else x
    end
  end

  def compile(p)
    lo, hi = p.values_at(:lo,:hi)
    ints = integers(min_value: lo, max_value: hi)
    a, b = p.values_at(:minimum,:maximum)
    case p[:kind]
    when "boolean", "weighted" then booleans(p: p.fetch(:p,0.5))
    when "streams"
      if p[:shrink]
        prefix = p[:steps][0...-1]
        chain = prefix.each_with_index.all? { |step, i| step == ["clone", i] }
        singleton = chain && !prefix.empty? && p[:steps].last.take(2) == ["int", prefix.size]
        siblings = p[:steps].take(2) == [["clone", 0], ["clone", 0]] &&
                   p[:steps].drop(2).map { |step| step.take(2) }.sort == [["int", 1], ["int", 2]]
        stem = p[:steps][0...-2]
        pair = !stem.empty? && stem.each_with_index.all? { |step, i| step == ["clone", i] } &&
               p[:steps].last(2).all? { |step| step.take(2) == ["int", stem.size] }
        if pair
          a, b = p[:steps].last(2).map { |step| step.size == 2 ? [lo,hi] : step.drop(2) }
          pair = a == b || (a.first.zero? && b.first.zero?)
        end
        unless singleton || siblings || pair
          raise NotImplementedError, "unsupported clone shrink"
        end
      end
      nil
    when "counted", "counted-sum"
      raise NotImplementedError, "unsupported count minimum" unless lo.zero?
      nil
    when "integer", "dependent" then ints
    when "float"
      floats(min_value: lo, max_value: hi, width: p[:width],
             exclude_min: p[:lo_open], exclude_max: p[:hi_open]).map { |x| ["f64", [x].pack("G").unpack1("H*")] }
    when "binary" then binary(min_size: a, max_size: b)
    when "characters"
      characters(**p.slice(:codec, :min_codepoint, :max_codepoint, :include_characters, :exclude_characters))
    when "text"
      return just("") if p[:alphabet] == "" && a.zero?
      text(min_size: a, max_size: b, alphabet: p[:alphabet])
    when "tree"
      recursive(ints, max_depth: p[:depth], max_leaves: p[:leaves]) { |child| tuples(child, child) }
    when "ipv4"
      Hegel::Generator.new(:ipv4) { |tc| Hegel::Addresses.ipv4(tc, p[:base], p[:prefix]) }
    when "ipv6"
      Hegel::Generator.new(:ipv6) do |tc|
        if p[:mixed] && tc.raw_integer(0,1).zero?
          Hegel::Addresses.ipv4(tc)
        else
          "%032x" % Hegel::Addresses.ipv6(tc)
        end
      end
    when "uuid"
      Hegel::Generator.new(:uuid) { |tc| Hegel::Addresses.uuid(tc, p[:version], p[:allow_nil]) }
    when "affine" then ints.map { |x| p[:scale] * x + p[:offset] }
    when "filter" then ints.filter { |x| x % p[:divisor] != 0 }
    when "sample" then sampled_from(p[:values])
    when "constant" then just(p[:value])
    when "branch" then one_of(*p[:parts].map { |q| compile(q) })
    when "tuple" then tuples(*p[:parts].map { |q| compile(q) })
    when "flatmap"
      ints.flat_map { |n| Hegel::Generator.new(:flags) { |tc| [n, Array.new(n) { tc.generate(booleans) }] } }
    when "list", "unique", "sequence", "set"
      inner = p[:element] ? compile(p[:element]) : ints
      gen = arrays(inner, min_size: a, max_size: b, unique: %w[set unique].include?(p[:kind]))
      p[:kind] == "set" ? gen.map { |xs| ["set", xs.sort] } : gen
    when "dict", "subsequence", "permutation"
      Hegel::Generator.new(p[:kind]) do |tc|
        values = p[:values]
        remaining = values.each_index.to_a
        selected = []
        while !remaining.empty? && (p[:kind] == "permutation" || tc.more(a,b,selected.size))
          i = remaining.delete_at(tc.integer(0,remaining.size-1))
          selected << (p[:kind] == "dict" ? [values[i], tc.generate(booleans)] : i)
        end
        next selected.to_h if p[:kind] == "dict"
        selected.sort! if p[:kind] == "subsequence"
        values.values_at(*selected)
      end
    else raise NotImplementedError, p[:kind]
    end
  end

  def run(request, blob: nil)
    p = request.fetch(:program)
    fail_always = request[:op] == "replay" && %w[tuple tree ipv4 ipv6 uuid binary text characters float].include?(p[:kind])
    replay = fail_always || (request[:op] == "replay" && %w[list integer affine streams counted counted-sum].include?(p[:kind]))
    by_total = p[:kind] == "counted-sum"
    if !replay && by_total && (!p[:fail_at] || (p[:shrink] != false && !(p[:shrink] == true && (p[:fail_at].zero? || (p[:fail_at] == 1 && p[:hi] <= 10)))))
      raise NotImplementedError, "counted-sum requires a threshold and can shrink to zero or one"
    end
    if replay
      blob = request.fetch(:blob)
      raise ArgumentError, "missing blob" unless blob.is_a?(String)
    elsif request.fetch(:op, "run") != "run"
      raise ArgumentError, "unsupported operation"
    end
    # Edited replay schedules need no reducer for the new shape.
    gen = compile(p) unless replay && p[:kind] == "streams"
    trace = []
    engine = Hegel::Engine.new(seed: replay ? 0 : request[:seed], test_cases: request.fetch(:budget,32),
                               suppress: p[:suppress_filter], shrink_counted: !by_total || p[:shrink], shrink_branches: p[:shrink], observer: trace.method(:<<)) do |tc|
      x = case p[:kind]
          when "streams"
            streams = [tc]
            p.fetch(:steps).each do |op, source, lo, hi|
              stream = streams.fetch(source)
              case op
              when "clone" then streams << stream.branch
              when "int" then stream.draw(integers(min_value: lo || p[:lo], max_value: hi || p[:hi]))
              when "boolean" then stream.draw(booleans)
              else raise NotImplementedError, op
              end
            end
            tc.drawn_values.sum { |v| v == true ? 1 : v == false ? 0 : v }
          when "counted", "counted-sum"
            readings = tc.draw_counted(max_count: p[:hi], sized: p[:sized])
            p[:kind] == "counted-sum" ? readings.sum : readings.length
          else tc.draw(gen)
          end
      raise Failure if fail_always
      if p[:kind] == "dependent"
        lo, hi = [x,tc.draw(gen)].minmax
        tc.draw(Hegel::Generator.new(:integer) { |t| t.integer(lo,hi,dependent: true) })
      end
      x = x.sum if p[:kind] == "list"
      tc.assume(x.even?) if p[:even_only]
      tc.assume(x % p[:multiple_of] == 0) if p[:multiple_of]
      raise Failure if p[:fail_at] && x.between?(p[:fail_at], p.fetch(:fail_through,x))
    end
    begin
      result = blob ? engine.replay(blob) : engine.run
    rescue Hegel::ReproductionMismatch
      # The worker can inspect a changed predicate that now passes.
      # Engine#replay still requires a failure. Invalid tapes never set final.
      raise unless replay && %w[list integer affine counted counted-sum streams].include?(p[:kind]) && p[:fail_at] && engine.final&.verdict == "pass"
    end
    error = engine.final&.error
    raise error if error && !error.is_a?(Failure)
    return encode({event: trace.fetch(0), blob: Hegel::Blob.encode(engine.final.tc.values)}) if replay
    if by_total && p[:shrink] && p[:fail_at] == 1
      first = trace.find { |e| e[:phase] == "generate" && e[:verdict] == "fail" }
      if first && (first[:draws][1] != 1 || p.fetch(:multiple_of, 1) != 1 || p[:even_only])
        raise NotImplementedError, "unsupported sum prefix"
      end
    end
    encode({trace: trace, result: result})
  end
end
