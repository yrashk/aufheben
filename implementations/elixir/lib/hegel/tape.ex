defmodule Hegel.Tape do
  @moduledoc false
  import Bitwise
  @limit 16 * 1024 * 1024

  def encode(xs) do
    raw = IO.iodata_to_binary([<<length(xs)::little-32>>, Enum.map(xs, &item/1)])
    packed = Hegel.ShortDeflate.pack(raw)

    if byte_size(packed) < byte_size(raw),
      do: Base.encode64(<<1, packed::binary>>),
      else: Base.encode64(<<0, raw::binary>>)
  end

  # Both strings and arbitrary bytes are binaries. Preserve the tag on
  # the tape so a valid UTF-8 byte vector cannot replay as text.
  def value(%{type: "clone", value: children}), do: {:clone, Enum.map(children, &value/1)}
  def value(%{type: "string", value: v}), do: {:string, v}
  def value(%{type: "bytes", value: v}), do: {:bytes, v}
  def value(%{value: v}), do: v

  defp item({:clone, children}),
    do: [<<5, length(children)::little-32>>, Enum.map(children, &item/1)]

  defp item(x) when is_float(x) or elem(x, 0) == :ieee, do: <<2, Hegel.Floats.bits(x)::little-64>>
  defp item({:bytes, b}), do: <<3, byte_size(b)::little-32, b::binary>>

  defp item({:raw_string, data}), do: <<4, div(byte_size(data), 4)::little-32, data::binary>>

  defp item({:string, s}) do
    data = :unicode.characters_to_binary(s, :utf8, {:utf32, :little})
    <<4, div(byte_size(data), 4)::little-32, data::binary>>
  end

  defp item(true), do: <<1, 1>>
  defp item(false), do: <<1, 0>>

  defp item(x) do
    n = div(Hegel.Stream.width(x), 8) + 1
    <<0, 10, n::little-32, x::signed-little-integer-size(n)-unit(8)>>
  end

  def decode(input) when byte_size(input) <= 2 * @limit do
    raw =
      case Base.decode64!(input) do
        <<0, data::binary>> when byte_size(data) <= @limit ->
          data

        <<1, data::binary>> ->
          z = :zlib.open()

          try do
            :ok = :zlib.inflateInit(z)
            out = inflate(z, data, @limit, [])
            :ok = :zlib.inflateEnd(z)
            out
          after
            :zlib.close(z)
          end
      end

    <<n::little-32, data::binary>> = raw
    {values, _} = parse(data, n, [], 0)
    values
  end

  defp inflate(z, data, left, acc) do
    {status, out} = :zlib.safeInflate(z, data)
    left = left - IO.iodata_length(out)
    if left < 0, do: raise(ArgumentError, "oversize tape")

    case status do
      :finished -> [out | acc] |> Enum.reverse() |> IO.iodata_to_binary()
      :continue -> inflate(z, <<>>, left, [out | acc])
    end
  end

  defp parse(data, 0, acc, _), do: {Enum.reverse(acc), data}

  defp parse(<<5, count::little-32, data::binary>>, n, acc, depth) when depth < 100 do
    {children, rest} = parse(data, count, [], depth + 1)
    parse(rest, n - 1, [{:clone, children} | acc], depth)
  end

  defp parse(<<2, bits::little-64, rest::binary>>, n, acc, depth),
    do: parse(rest, n - 1, [Hegel.Floats.real(bits) | acc], depth)

  defp parse(<<3, size::little-32, b::binary-size(size), rest::binary>>, n, acc, depth),
    do: parse(rest, n - 1, [{:bytes, b} | acc], depth)

  defp parse(
         <<4, size::little-32, data::binary-size(size)-unit(32), rest::binary>>,
         n,
         acc,
         depth
       ) do
    # V1 permits unused text with non-scalar u32 values. Keep its bytes
    # distinct from valid strings so an attempted text draw still fails.
    item =
      case :unicode.characters_to_binary(data, {:utf32, :little}, :utf8) do
        s when is_binary(s) -> {:string, s}
        _ -> {:raw_string, data}
      end

    parse(rest, n - 1, [item | acc], depth)
  end

  defp parse(<<1, b, rest::binary>>, n, acc, depth), do: parse(rest, n - 1, [b != 0 | acc], depth)

  defp parse(<<0, 10, size::little-32, rest::binary>>, n, acc, depth),
    do: integer(rest, size, n, acc, true, depth)

  defp parse(<<0, t, rest::binary>>, n, acc, depth) when t < 10,
    do: integer(rest, 1 <<< rem(t, 5), n, acc, t < 5, depth)

  defp integer(data, size, n, acc, signed, depth) do
    <<x::little-integer-size(size)-unit(8), rest::binary>> = data
    y = if signed and size > 0 and x >= 1 <<< (8 * size - 1), do: x - (1 <<< (8 * size)), else: x
    parse(rest, n - 1, [y | acc], depth)
  end
end
