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
    131
  ]
  @distances [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129]
  @order [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

  def pack(data) when byte_size(data) > 147, do: :zlib.compress(data)

  def pack(data) do
    items = tokens(data, 0)
    {header, lit, dist} = header(byte_size(data), items)
    l = codes(lit)
    d = codes(dist)
    bits = :erlang.list_to_bitstring([header | Enum.map(items, &item(&1, l, d))])
    pad = band(-bit_size(bits), 7)
    body = for <<(x <- <<bits::bitstring, 0::size(pad)>>)>>, into: <<>>, do: <<reverse(x, 8)>>
    <<120, 156, body::binary, :erlang.adler32(data)::32>>
  catch
    :long_code -> :zlib.compress(data)
  end

  defp reverse(x, n), do: Enum.reduce(0..(n - 1)//1, 0, fn i, a -> 2 * a + band(x >>> i, 1) end)
  defp little(x, n), do: <<reverse(x, n)::size(n)>>
  defp slot(table, x), do: length(Enum.take_while(table, &(&1 <= x))) - 1

  defp longest(data, i) do
    suffix = binary_part(data, i, byte_size(data) - i)

    Enum.reduce((i - 1)..1//-1, {2, 0}, fn j, {best, _} = acc ->
      k = :binary.longest_common_prefix([suffix, binary_part(data, j, byte_size(data) - j)])
      if k > best, do: {k, i - j}, else: acc
    end)
  end

  defp tokens(data, i) when byte_size(data) == i, do: [{256, 0, 0}]

  defp tokens(data, i) do
    {n, d} = longest(data, i)

    if d == 0 or elem(longest(data, i + 1), 0) > n do
      [{:binary.at(data, i), 0, 0} | tokens(data, i + 1)]
    else
      [{257 + slot(@lengths, n), n, d} | tokens(data, i + n)]
    end
  end

  defp widths(symbols, minimum) do
    size = max(minimum, Enum.max([0 | symbols]) + 1)
    queue = Enum.frequencies(symbols) |> Enum.map(fn {v, w} -> {w, v, [v]} end) |> Enum.sort()
    sizes = merge(queue, size, %{})
    for i <- 0..(size - 1), do: Map.get(sizes, i, 0)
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

    sizes = widths(Enum.map(runs, &elem(&1, 0)), 19)
    if Enum.max(sizes) > 7, do: throw(:long_code)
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
      little(n - Enum.at(@lengths, i), max(0, div(i, 4) - 1)),
      dist[j],
      little(d - Enum.at(@distances, j), max(0, div(j, 2) - 1))
    ]
  end
end
