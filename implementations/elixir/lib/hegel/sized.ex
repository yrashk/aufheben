defmodule Hegel.Sized do
  @moduledoc false
  alias Hegel.{Generator, Stream, TestCase}

  defp bounds(opts) do
    a = Keyword.get(opts, :min_size, 0)
    b = Keyword.get(opts, :max_size, max(a, 100))

    unless is_integer(a) and is_integer(b) and a >= 0 and a <= b,
      do: raise(ArgumentError, "invalid size")

    {a, b}
  end

  defp size(_, a, a), do: a

  defp size(r, a, b) do
    p = 1 - 1 / (2 + min(max(a, 5), (b - a) / 2))
    u = Stream.unit(r)
    if u == 0, do: b, else: min(b, a + trunc(:math.log(u) / :math.log(p)))
  end

  defp generator(kind, c, [first | _] = pool, random, valid) do
    draw = fn
      nil ->
        first

      {r, _} ->
        if Stream.unit(r) < min(0.5, length(pool) * 0.01),
          do: Stream.pick(r, pool),
          else: random.(r)
    end

    %Generator{shape: kind, draw: fn tc -> TestCase.sized(tc, kind, c, draw, valid) end}
  end

  def binary(opts) do
    {a, b} = bounds(Keyword.validate!(opts, [:min_size, :max_size]))

    pool =
      [:binary.copy(<<0>>, a)] ++
        if(a == 0 and b > 0, do: [<<0>>], else: []) ++
        if a <= 1 and b >= 1, do: [<<255>>], else: []

    generator(
      "bytes",
      %{min_size: a, max_size: b},
      pool,
      fn r ->
        for _ <- 1..size(r, a, b)//1, into: <<>>, do: <<Bitwise.bsr(Stream.word(r), 32)>>
      end,
      &(is_binary(&1) and byte_size(&1) in a..b)
    )
  end

  def text(opts) do
    opts = Keyword.validate!(opts, [:min_size, :max_size, :alphabet])
    {a, b} = bounds(opts)

    ranges =
      case opts[:alphabet] do
        nil -> [[0, 0xD7FF], [0xE000, 0x10FFFF]]
        s -> normalize(for c <- String.to_charlist(s), do: [c, c])
      end

    strings(a, b, ranges)
  end

  def characters(opts) do
    opts =
      Keyword.validate!(opts,
        codec: "utf-8",
        min_codepoint: 0,
        max_codepoint: 0x10FFFF,
        include_characters: "",
        exclude_characters: ""
      )

    limit =
      Map.fetch!(
        %{"ascii" => 127, "utf-8" => 0x10FFFF, "latin-1" => 255, "iso-8859-1" => 255},
        opts[:codec]
      )

    lo = opts[:min_codepoint]
    upper = opts[:max_codepoint]

    unless is_integer(lo) and is_integer(upper) and lo >= 0 and lo <= upper and upper <= 0x10FFFF,
      do: raise(ArgumentError, "invalid character bounds")

    hi = min(limit, upper)
    add = String.to_charlist(opts[:include_characters])
    remove = String.to_charlist(opts[:exclude_characters])

    if Enum.any?(add, &(&1 in remove or &1 > limit)),
      do: raise(ArgumentError, "invalid inclusion")

    ranges = [[lo, min(hi, 0xD7FF)], [max(lo, 0xE000), hi]]

    ranges =
      Enum.reduce(remove, ranges, fn c, rs ->
        Enum.flat_map(rs, fn [l, h] ->
          if c in l..h//1, do: [[l, c - 1], [c + 1, h]], else: [[l, h]]
        end)
      end)

    strings(1, 1, normalize(ranges ++ Enum.map(add, &[&1, &1])))
  end

  defp normalize(ranges) do
    ranges
    |> Enum.sort()
    |> Enum.reduce([], fn
      [l, h], acc when l > h -> acc
      [l, h], [[a, b] | rest] when l <= b + 1 -> [[a, max(b, h)] | rest]
      interval, acc -> [interval | acc]
    end)
    |> Enum.reverse()
  end

  defp nth([[l, h] | _], i) when i <= h - l, do: l + i
  defp nth([[l, h] | t], i), do: nth(t, i - (h - l + 1))

  # The first band starts at '0', then the lower codepoints appear in reverse.
  defp order(rs) do
    count = fn pivot -> Enum.sum(for [l, h] <- rs, do: max(0, min(h + 1, pivot) - l)) end
    n = count.(0x110000)
    start = count.(?0)
    stop = min(n, count.(?Z) + 1)

    {n,
     fn i ->
       cond do
         i < stop - start -> nth(rs, i + start)
         i < stop -> nth(rs, stop - 1 - i)
         true -> nth(rs, i)
       end
     end}
  end

  defp strings(0, _, []), do: %Generator{shape: :empty_text, draw: fn _ -> "" end}
  defp strings(_, _, []), do: raise(ArgumentError, "empty character domain")

  defp strings(a, b, rs) do
    {n, at} = order(rs)

    allowed = fn xs ->
      length(xs) in a..b and Enum.all?(xs, fn c -> Enum.any?(rs, fn [l, h] -> c in l..h end) end)
    end

    first = <<at.(0)::utf8>>

    pool =
      [String.duplicate(first, a)] ++
        if(a == 0 and b > 0, do: [""], else: []) ++
        for(k <- [1, 2], k in a..b, do: String.duplicate(first, k)) ++
        for xs <- constants(), allowed.(xs), do: List.to_string(xs)

    sample = fn r ->
      subset =
        for _ <- 1..(1 + Stream.index(r, min(n, 10))) do
          i =
            cond do
              n <= 256 -> Stream.index(r, n)
              Stream.unit(r) < 0.2 -> 256 + Stream.index(r, n - 256)
              true -> Stream.index(r, 256)
            end

          at.(i)
        end

      for _ <- 1..size(r, a, b)//1, into: <<>>, do: <<Stream.pick(r, subset)::utf8>>
    end

    generator(
      "string",
      %{min_size: a, max_size: b, intervals: rs},
      pool,
      sample,
      &(is_binary(&1) and String.valid?(&1) and allowed.(String.to_charlist(&1)))
    )
  end

  # Hegel GLOBAL_CONSTANTS_STRINGS, see LICENSE.hegel.
  defp constants,
    do: [
      ~c"undefined",
      ~c"null",
      ~c"NULL",
      ~c"nil",
      ~c"NIL",
      ~c"true",
      ~c"false",
      ~c"True",
      ~c"False",
      ~c"TRUE",
      ~c"FALSE",
      ~c"None",
      ~c"none",
      ~c"if",
      ~c"then",
      ~c"else",
      ~c"__dict__",
      ~c"__proto__",
      ~c"0",
      ~c"1e100",
      ~c"0..0",
      ~c"0/0",
      ~c"1/0",
      ~c"+0.0",
      ~c"Infinity",
      ~c"-Infinity",
      ~c"Inf",
      ~c"INF",
      ~c"NaN",
      ~c"999999999999999999999999999999",
      ~c",./;'[]\u{5c}-=<>?:\u{22}{}|_+!@\u{23}$%^&*()`~",
      ~c"Ω≈ç√∫˜µ≤≥÷åß∂ƒ©˙∆˚¬…æœ∑´®†¥¨ˆøπ“‘¡™£¢∞§¶•ªº–≠¸˛Ç◊ı˜Â¯˘¿ÅÍÎÏ˝ÓÔÒÚÆ☃Œ„´‰ˇÁ¨ˆØ∏”’`⁄€‹›ﬁﬂ‡°·‚—±",
      ~c"Ⱥ",
      ~c"Ⱦ",
      ~c"æœÆŒﬀʤʨß",
      ~c"(╯°□°）╯︵ ┻━┻)",
      ~c"😍",
      ~c"🇺🇸",
      ~c"🏻",
      ~c"👍🏻",
      ~c"الكل في المجمو عة",
      ~c"᚛ᚄᚓᚐᚋᚒᚄ ᚑᚄᚂᚑᚏᚅ᚜",
      ~c"กา",
      ~c"ก ำกำ",
      ~c"𝐓𝐡𝐞 𝐪𝐮𝐢𝐜𝐤 𝐛𝐫𝐨𝐰𝐧 𝐟𝐨𝐱 𝐣𝐮𝐦𝐩𝐬 𝐨𝐯𝐞𝐫 𝐭𝐡𝐞 𝐥𝐚𝐳𝐲 𝐝𝐨𝐠",
      ~c"𝕿𝖍𝖊 𝖖𝖚𝖎𝖈𝖐 𝖇𝖗𝖔𝖜𝖓 𝖋𝖔𝖝 𝖏𝖚𝖒𝖕𝖘 𝖔𝖛𝖊𝖗 𝖙𝖍𝖊 𝖑𝖆𝖟𝖞 𝖉𝖔𝖌",
      ~c"𝑻𝒉𝒆 𝒒𝒖𝒊𝒄𝒌 𝒃𝒓𝒐𝒘𝒏 𝒇𝒐𝒙 𝒋𝒖𝒎𝒑𝒔 𝒐𝒗𝒆𝒓 𝒕𝒉𝒆 𝒍𝒂𝒛𝒚 𝒅𝒐𝒈",
      ~c"𝓣𝓱𝓮 𝓺𝓾𝓲𝓬𝓴 𝓫𝓻𝓸𝔀𝓷 𝓯𝓸𝔁 𝓳𝓾𝓶𝓹𝓼 𝓸𝓿𝓮𝓻 𝓽𝓱𝓮 𝓵𝓪𝔃𝔂 𝓭𝓸𝓰",
      ~c"𝕋𝕙𝕖 𝕢𝕦𝕚𝕔𝕜 𝕓𝕣𝕠𝕨𝕟 𝕗𝕠𝕩 𝕛𝕦𝕞𝕡𝕤 𝕠𝕧𝕖𝕣 𝕥𝕙𝕖 𝕝𝕒𝕫𝕪 𝕕𝕠𝕘",
      ~c"ʇǝɯɐ ʇᴉs ɹolop ɯnsdᴉ ɯǝɹo˥",
      ~c"NUL",
      ~c"COM1",
      ~c"LPT1",
      ~c"Scunthorpe",
      ~c"Ṱ̺̺̕o͞ ̷i̲̬͇̪͙n̝̗͕v̟̜̘̦͟o̶̙̰̠kè͚̮̺̪̹̱̤ ̖t̝͕̳̣̻̪͞h̼͓̲̦̳̘̲e͇̣̰̦̬͎ ̢̼̻̱̘h͚͎͙̜̣̲ͅi̦̲̣̰̤v̻͍e̺̭̳̪̰-m̢iͅn̖̺̞̲̯̰d̵̼̟͙̩̼̘̳ ̞̥̱̳̭r̛̗̘e͙p͠r̼̞̻̭̗e̺̠̣͟s̘͇̳͍̝͉e͉̥̯̞̲͚̬͜ǹ̬͎͎̟̖͇̤t͍̬̤͓̼̭͘ͅi̪̱n͠g̴͉ ͏͉ͅc̬̟h͡a̫̻̯͘o̫̟̖͍̙̝͉s̗̦̲.̨̹͈̣",
      ~c"मनीष منش",
      ~c"पन्ह पन्ह त्र र्च कृकृ ड्ड न्हृे إلا بسم الله",
      ~c"lorem لا بسم الله ipsum 你好1234你好",
      ~c"a\u{a}b\u{d}c\u{85}d\u{b}e\u{c}f\u{2028}g\u{2029}h\u{d}\u{a}i"
    ]
end
