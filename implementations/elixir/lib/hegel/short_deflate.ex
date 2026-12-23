defmodule Hegel.ShortDeflate do
  @moduledoc false
  # Single-block V1 bodies following miniz_oxide 0.8.9 and RFC 1951. See LICENSE.miniz.
  import Bitwise

  @lengths [
    3,
    4,
    5,
    6,
    7,
    8,
    9,
    10,
    11,
    13,
    15,
    17,
    19,
    23,
    27,
    31,
    35,
    43,
    51,
    59,
    67,
    83,
    99,
    115,
    131,
    163,
    195,
    227,
    258
  ]
  @distances [
    1,
    2,
    3,
    4,
    5,
    7,
    9,
    13,
    17,
    25,
    33,
    49,
    65,
    97,
    129,
    193,
    257,
    385,
    513,
    769,
    1025,
    1537,
    2049,
    3073,
    4097,
    6145
  ]
  @order [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

  def pack(data) when byte_size(data) > 8192, do: :zlib.compress(data)

  def pack(data) do
    items = tokens(data, chain(data), 0)
    {header, lit, dist} = header(byte_size(data), items)
    l = codes(lit)
    d = codes(dist)
    bits = :erlang.list_to_bitstring([header | Enum.map(items, &item(&1, l, d))])
    pad = band(-bit_size(bits), 7)
    body = for <<(x <- <<bits::bitstring, 0::size(pad)>>)>>, into: <<>>, do: <<reverse(x, 8)>>
    <<120, 156, body::binary, :erlang.adler32(data)::32>>
  end

  defp reverse(x, n), do: Enum.reduce(0..(n - 1)//1, 0, fn i, a -> 2 * a + band(x >>> i, 1) end)
  defp little(x, n), do: <<reverse(x, n)::size(n)>>
  defp slot(table, x), do: length(Enum.take_while(table, &(&1 <= x))) - 1

  defp chain(data) do
    {_, links} =
      Enum.reduce(1..(byte_size(data) - 3)//1, {%{}, %{}}, fn i, {heads, links} ->
        <<a, b, c>> = binary_part(data, i, 3)
        key = band(bxor(bxor(a <<< 10, b <<< 5), c), 32767)
        {Map.put(heads, key, i), Map.put(links, i, Map.get(heads, key, 0))}
      end)

    links
  end

  defp longest(data, links, i, start) do
    limit = min(258, byte_size(data) - i)
    groups = if start < 32, do: 43, else: 11
    probe(data, links, i, i, limit, groups, 3, start, 0)
  end

  # Each probe group ends on a two-byte suffix hit or three misses.
  defp probe(_, _, _, _, limit, groups, _, n, d) when n >= limit or groups == 0, do: {n, d}

  defp probe(data, links, i, j, limit, groups, left, n, d) do
    p = Map.get(links, j, 0)

    cond do
      p == 0 ->
        {n, d}

      binary_part(data, i + n - 1, 2) == binary_part(data, p + n - 1, 2) ->
        k =
          :binary.longest_common_prefix([
            binary_part(data, i, limit),
            binary_part(data, p, limit)
          ])

        dist = if k > n, do: i - p, else: d
        probe(data, links, i, p, limit, groups - 1, 3, max(n, k), dist)

      left == 1 ->
        probe(data, links, i, p, limit, groups - 1, 3, n, d)

      true ->
        probe(data, links, i, p, limit, groups, left - 1, n, d)
    end
  end

  defp tokens(data, _, i) when byte_size(data) == i, do: [{256, 0, 0}]
  defp tokens(data, links, i), do: token(data, links, i, longest(data, links, i, 2))

  defp token(data, links, i, {_, 0}),
    do: [{:binary.at(data, i), 0, 0} | tokens(data, links, i + 1)]

  defp token(data, links, i, {n, d}) do
    case n < 128 && longest(data, links, i + 1, n) do
      {_, offset} = next when offset > 0 ->
        [{:binary.at(data, i), 0, 0} | token(data, links, i + 1, next)]

      _ ->
        [{257 + slot(@lengths, n), n, d} | tokens(data, links, i + n)]
    end
  end

  defp widths(symbols, minimum, limit \\ 15) do
    size = max(minimum, Enum.max([0 | symbols]) + 1)
    queue = Enum.frequencies(symbols) |> Enum.map(fn {v, w} -> {w, v, [v]} end) |> Enum.sort()
    sizes = merge(queue, size, %{}) |> limit_widths(queue, limit)
    for i <- 0..(size - 1), do: Map.get(sizes, i, 0)
  end

  # miniz_oxide enforce_max_code_size. Clamp the depths, then count the
  # occupied slots at the deepest level. Break ties by original symbol.
  defp limit_widths(sizes, queue, limit) do
    if Enum.any?(sizes, fn {_, w} -> w > limit end) do
      counts = Enum.frequencies_by(sizes, fn {_, w} -> min(w, limit) end)
      slots = Enum.sum_by(counts, fn {w, n} -> n <<< (limit - w) end)
      balanced = redistribute(counts, limit, slots - (1 <<< limit))
      depths = Enum.flat_map(limit..1//-1, &List.duplicate(&1, Map.get(balanced, &1, 0)))
      Map.new(Enum.zip(queue, depths), fn {{_, symbol, _}, width} -> {symbol, width} end)
    else
      sizes
    end
  end

  defp redistribute(counts, _, 0), do: counts

  defp redistribute(counts, limit, extra) do
    # Delete one excess leaf and split a shorter leaf to keep the alphabet.
    w = Enum.find((limit - 1)..1//-1, &(Map.get(counts, &1, 0) > 0))

    counts
    |> Map.update!(limit, &(&1 - 1))
    |> Map.update!(w, &(&1 - 1))
    |> Map.update(w + 1, 2, &(&1 + 2))
    |> redistribute(limit, extra - 1)
  end

  defp merge([], _, m), do: m
  defp merge([{_, _, [v]}], _, m), do: Map.put(m, v, 1)
  defp merge([_], _, m), do: m

  defp merge([{a, _, x}, {b, _, y} | tail], serial, m) do
    leaves = x ++ y
    sizes = Enum.reduce(leaves, m, fn v, acc -> Map.update(acc, v, 1, &(&1 + 1)) end)
    merge(Enum.sort([{a + b, serial, leaves} | tail]), serial + 1, sizes)
  end

  defp codes(sizes) do
    ordered = Enum.with_index(sizes) |> Enum.reject(fn {w, _} -> w == 0 end) |> Enum.sort()

    {_, _, table} =
      Enum.reduce(ordered, {0, 0, %{}}, fn {w, i}, {prev, next, acc} ->
        code = next <<< (w - prev)
        {w, code + 1, Map.put(acc, i, <<code::size(w)>>)}
      end)

    table
  end

  defp repeat(w, n) when n < 3, do: List.duplicate({w, 0, 0}, n)
  defp repeat(0, n) when n <= 10, do: [{17, n - 3, 3}]
  defp repeat(0, n), do: [{18, min(n, 138) - 11, 7} | repeat(0, max(0, n - 138))]
  defp repeat(w, n), do: [{16, min(n, 6) - 3, 2} | repeat(w, max(0, n - 6))]

  defp header(n, _) when n < 48 do
    {little(3, 3),
     List.duplicate(8, 144) ++
       List.duplicate(9, 112) ++ List.duplicate(7, 24) ++ List.duplicate(8, 8),
     List.duplicate(5, 32)}
  end

  defp header(_, items) do
    l = widths(Enum.map(items, &elem(&1, 0)), 257)
    d = widths(for({_, _, x} <- items, x > 0, do: slot(@distances, x)), 1)

    runs =
      Enum.chunk_by(l ++ d, & &1)
      |> Enum.flat_map(fn
        [0 | _] = xs -> repeat(0, length(xs))
        [w | xs] -> [{w, 0, 0} | repeat(w, length(xs))]
      end)

    sizes = widths(Enum.map(runs, &elem(&1, 0)), 19, 7)
    table = codes(sizes)
    ordered = Enum.map(@order, &Enum.at(sizes, &1))
    count = max(4, ordered |> Enum.reverse() |> Enum.drop_while(&(&1 == 0)) |> length())

    h = [
      little(5, 3),
      little(length(l) - 257, 5),
      little(length(d) - 1, 5),
      little(count - 4, 4),
      Enum.map(Enum.take(ordered, count), &little(&1, 3)),
      for({v, x, w} <- runs, do: [table[v], little(x, w)])
    ]

    {h, l, d}
  end

  defp item({v, _, 0}, lit, _), do: lit[v]

  defp item({v, n, d}, lit, dist) do
    i = v - 257
    j = slot(@distances, d)

    [
      lit[v],
      little(n - Enum.at(@lengths, i), if(i == 28, do: 0, else: max(0, div(i, 4) - 1))),
      dist[j],
      little(d - Enum.at(@distances, j), max(0, div(j, 2) - 1))
    ]
  end
end
