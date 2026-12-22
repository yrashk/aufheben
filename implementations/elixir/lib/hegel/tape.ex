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
