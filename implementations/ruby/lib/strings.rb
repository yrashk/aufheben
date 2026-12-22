# frozen_string_literal: true

module Hegel
  # Hegel GLOBAL_CONSTANTS_STRINGS in sampling order. See LICENSE.hegel.
  class StringDistribution
    CONSTANTS = [
      "undefined",
      "null",
      "NULL",
      "nil",
      "NIL",
      "true",
      "false",
      "True",
      "False",
      "TRUE",
      "FALSE",
      "None",
      "none",
      "if",
      "then",
      "else",
      "__dict__",
      "__proto__",
      "0",
      "1e100",
      "0..0",
      "0/0",
      "1/0",
      "+0.0",
      "Infinity",
      "-Infinity",
      "Inf",
      "INF",
      "NaN",
      "999999999999999999999999999999",
      ",./;'[]\\-=<>?:\"{}|_+!@\#$%^&*()`~",
      "Ω≈ç√∫˜µ≤≥÷åß∂ƒ©˙∆˚¬…æœ∑´®†¥¨ˆøπ“‘¡™£¢∞§¶•ªº–≠¸˛Ç◊ı˜Â¯˘¿ÅÍÎÏ˝ÓÔÒÚÆ☃Œ„´‰ˇÁ¨ˆØ∏”’`⁄€‹›ﬁﬂ‡°·‚—±",
      "Ⱥ",
      "Ⱦ",
      "æœÆŒﬀʤʨß",
      "(╯°□°）╯︵ ┻━┻)",
      "😍",
      "🇺🇸",
      "🏻",
      "👍🏻",
      "الكل في المجمو عة",
      "᚛ᚄᚓᚐᚋᚒᚄ ᚑᚄᚂᚑᚏᚅ᚜",
      "กา",
      "ก ำกำ",
      "𝐓𝐡𝐞 𝐪𝐮𝐢𝐜𝐤 𝐛𝐫𝐨𝐰𝐧 𝐟𝐨𝐱 𝐣𝐮𝐦𝐩𝐬 𝐨𝐯𝐞𝐫 𝐭𝐡𝐞 𝐥𝐚𝐳𝐲 𝐝𝐨𝐠",
      "𝕿𝖍𝖊 𝖖𝖚𝖎𝖈𝖐 𝖇𝖗𝖔𝖜𝖓 𝖋𝖔𝖝 𝖏𝖚𝖒𝖕𝖘 𝖔𝖛𝖊𝖗 𝖙𝖍𝖊 𝖑𝖆𝖟𝖞 𝖉𝖔𝖌",
      "𝑻𝒉𝒆 𝒒𝒖𝒊𝒄𝒌 𝒃𝒓𝒐𝒘𝒏 𝒇𝒐𝒙 𝒋𝒖𝒎𝒑𝒔 𝒐𝒗𝒆𝒓 𝒕𝒉𝒆 𝒍𝒂𝒛𝒚 𝒅𝒐𝒈",
      "𝓣𝓱𝓮 𝓺𝓾𝓲𝓬𝓴 𝓫𝓻𝓸𝔀𝓷 𝓯𝓸𝔁 𝓳𝓾𝓶𝓹𝓼 𝓸𝓿𝓮𝓻 𝓽𝓱𝓮 𝓵𝓪𝔃𝔂 𝓭𝓸𝓰",
      "𝕋𝕙𝕖 𝕢𝕦𝕚𝕔𝕜 𝕓𝕣𝕠𝕨𝕟 𝕗𝕠𝕩 𝕛𝕦𝕞𝕡𝕤 𝕠𝕧𝕖𝕣 𝕥𝕙𝕖 𝕝𝕒𝕫𝕪 𝕕𝕠𝕘",
      "ʇǝɯɐ ʇᴉs ɹolop ɯnsdᴉ ɯǝɹo˥",
      "NUL",
      "COM1",
      "LPT1",
      "Scunthorpe",
      "Ṱ̺̺̕o͞ ̷i̲̬͇̪͙n̝̗͕v̟̜̘̦͟o̶̙̰̠kè͚̮̺̪̹̱̤ ̖t̝͕̳̣̻̪͞h̼͓̲̦̳̘̲e͇̣̰̦̬͎ ̢̼̻̱̘h͚͎͙̜̣̲ͅi̦̲̣̰̤v̻͍e̺̭̳̪̰-m̢iͅn̖̺̞̲̯̰d̵̼̟͙̩̼̘̳ ̞̥̱̳̭r̛̗̘e͙p͠r̼̞̻̭̗e̺̠̣͟s̘͇̳͍̝͉e͉̥̯̞̲͚̬͜ǹ̬͎͎̟̖͇̤t͍̬̤͓̼̭͘ͅi̪̱n͠g̴͉ ͏͉ͅc̬̟h͡a̫̻̯͘o̫̟̖͍̙̝͉s̗̦̲.̨̹͈̣",
      "मनीष منش",
      "पन्ह पन्ह त्र र्च कृकृ ड्ड न्हृे إلا بسم الله",
      "lorem لا بسم الله ipsum 你好1234你好",
      "a\nb\rcd\u000be\ff\u2028g\u2029h\r\ni",
    ].freeze
    attr_reader :constraints, :type

    def initialize(kind, minimum, maximum, alphabet: nil, codec: nil, min_codepoint: nil, max_codepoint: nil,
                   include_characters: "", exclude_characters: "")
      @min, @max = minimum, maximum || (minimum > 100 ? minimum + 100 : 100)
      raise Error, "#{kind}: max_size < min_size" if @max < @min
      raise Error, "#{kind}: negative min_size" if @min < 0
      @constraints = {min_size: @min, max_size: @max}
      if kind == :binary
        @type = "bytes"
        @pool = ["\0".b * @min]
        @pool << "\0".b if @min.zero? && @max.positive?
        @pool << [255].pack("C") if 1.between?(@min, @max)
        return
      end

      @type = "string"
      @intervals = []
      if alphabet
        raise Error, "cannot combine alphabet with character options" if codec || min_codepoint || max_codepoint || !include_characters.empty? || !exclude_characters.empty?
        alphabet.codepoints.uniq.sort.each do |cp|
          if !@intervals.empty? && @intervals.last[1] + 1 == cp
            @intervals.last[1] = cp
          else
            @intervals << [cp, cp]
          end
        end
      else
        limit = {"ascii" => 127, "latin-1" => 255, "utf-8" => 0x10ffff}.fetch(codec || "utf-8") do
          raise Error, "unsupported codec"
        end
        lo, hi = min_codepoint || 0, [max_codepoint || limit, limit].min
        excluded = exclude_characters.codepoints.uniq.sort
        parts = include_characters.codepoints.map do |cp|
          raise Error, "invalid character inclusion" if cp > limit || excluded.include?(cp)
          [cp,cp]
        end
        [[lo, [hi,0xd7ff].min], [[lo,0xe000].max,hi]].each do |first,last|
          excluded.each do |cp|
            next unless cp.between?(first,last)
            parts << [first,cp-1] if first < cp
            first = cp+1
          end
          parts << [first,last] if first <= last
        end
        parts.sort.each do |first,last|
          if !@intervals.empty? && @intervals.last[1]+1 >= first
            @intervals.last[1] = [last,@intervals.last[1]].max
          else
            @intervals << [first,last]
          end
        end
      end
      @constraints[:intervals] = @intervals
      @count = 0
      @ends = @intervals.map { |x,y| @count += y - x + 1 }
      raise Error, "empty alphabet" if @count.zero? && @min.positive?
      @start = below(48)
      @stop = [@count, below(90) + 1].min
      zero = @count.zero? ? "" : at(0)
      @pool = [zero * @min]
      @pool << "" if @min.zero? && @max.positive?
      [1,2].each { |k| @pool << zero * k if k.between?(@min, @max) }
      @pool.concat(CONSTANTS.select { |s| valid?(s) })
    end

    def below(cp)
      @intervals.sum { |x,y| (cp - x).clamp(0, y - x + 1) }
    end

    def at(i)
      # Shrink order starts at '0', then visits the preceding scalars in reverse.
      j = i < @stop - @start ? i + @start : i < @stop ? @stop - i - 1 : i
      k = @ends.bsearch_index { |n| n > j }
      (@intervals[k][1] + 1 + j - @ends[k]).chr(Encoding::UTF_8)
    end

    def valid?(s)
      return false unless s.is_a?(String) && s.size.between?(@min, @max)
      return s.encoding == Encoding::BINARY if @type == "bytes"
      s.encoding == Encoding::UTF_8 && s.valid_encoding? &&
        s.each_codepoint.all? { |cp| @intervals.any? { |x,y| cp.between?(x,y) } }
    end

    def size(r)
      return @min if @min == @max
      p = 1 - 1.0 / (2 + [[@min, 5].max, (@max - @min) / 2.0].min)
      u = r.unit
      u.zero? ? @max : [@max, @min + (Math.log(u) / Math.log(p)).floor].min
    end

    def sample(r)
      return @pool.first if !r || @count == 0
      return r.pick(@pool) if r.unit < [0.5, @pool.size * 0.01].min
      return Array.new(size(r)) { (r.word >> 32) & 255 }.pack("C*") if @type == "bytes"
      subset = Array.new(1 + r.index([10, @count].min)) do
        at(@count <= 256 ? r.index(@count) : r.unit < 0.2 ? 256 + r.index(@count - 256) : r.index(256))
      end
      Array.new(size(r)) { r.pick(subset) }.join.force_encoding(Encoding::UTF_8)
    end
  end

  class TestCase
    def sized_string(spec)
      value = prefix
      unless spec.valid?(value)
        raise ReproductionMismatch, "invalid string choice" if @tape && !@rng
        value = spec.sample(@rng)
      end
      @nodes << {type: spec.type, value: value.dup.freeze, constraints: spec.constraints, was_forced: false}
      value.dup
    end
  end

  module Builders
    def text(min_size: 0, max_size: nil, **options)
      spec = nil
      Generator.new(:text) do |tc|
        spec ||= StringDistribution.new(:text, min_size, max_size, **options)
        tc.sized_string(spec)
      end
    end

    def characters(**options)
      text(min_size: 1, max_size: 1, **options)
    end

    def binary(min_size: 0, max_size: nil)
      spec = nil
      Generator.new(:binary) do |tc|
        spec ||= StringDistribution.new(:binary, min_size, max_size)
        tc.sized_string(spec)
      end
    end
  end
end
