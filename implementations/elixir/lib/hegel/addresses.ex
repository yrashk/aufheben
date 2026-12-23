defmodule Hegel.Addresses do
  @moduledoc false
  import Bitwise
  alias Hegel.{Generator, TestCase}

  # Ordered networks from libhegel special.rs (MIT, see LICENSE.hegel).
  # Each pair gives the base and number of host bits.
  @v4 {
    {0x00000000, 24},
    {0x0A000000, 24},
    {0x64400000, 22},
    {0x7F000000, 24},
    {0xA9FE0000, 16},
    {0xAC100000, 20},
    {0xC0000000, 8},
    {0xC0000000, 3},
    {0xC0000008, 0},
    {0xC0000009, 0},
    {0xC000000A, 0},
    {0xC00000AA, 0},
    {0xC00000AB, 0},
    {0xC0000200, 8},
    {0xC01FC400, 8},
    {0xC034C100, 8},
    {0xC0586300, 8},
    {0xC0A80000, 16},
    {0xC0AF3000, 8},
    {0xC6120000, 17},
    {0xC6336400, 8},
    {0xCB007100, 8},
    {0xF0000000, 28},
    {0xFFFFFFFF, 0}
  }
  @v6 {
    {0x00000000000000000000000000000001, 0},
    {0x00000000000000000000000000000000, 0},
    {0x00000000000000000000FFFF00000000, 32},
    {0x0064FF9B000000000000000000000000, 32},
    {0x0064FF9B000100000000000000000000, 80},
    {0x01000000000000000000000000000000, 64},
    {0x20010000000000000000000000000000, 105},
    {0x20010000000000000000000000000000, 96},
    {0x20010001000000000000000000000001, 0},
    {0x20010001000000000000000000000002, 0},
    {0x20010002000000000000000000000000, 80},
    {0x20010003000000000000000000000000, 96},
    {0x20010004011200000000000000000000, 80},
    {0x20010010000000000000000000000000, 100},
    {0x20010020000000000000000000000000, 100},
    {0x20010DB8000000000000000000000000, 96},
    {0x20020000000000000000000000000000, 112},
    {0x2620004F800000000000000000000000, 80},
    {0xFC000000000000000000000000000000, 121},
    {0xFE800000000000000000000000000000, 118}
  }

  # Internal fields do not create individually copyable integer spans.
  defp field(tc, hi, lo \\ 0),
    do: TestCase.generate_raw!(tc, %{type: :integer, min_value: lo, max_value: hi, labels: []})

  defp words(tc), do: field(tc, (1 <<< 64) - 1) <<< 64 ||| field(tc, (1 <<< 64) - 1)

  defp special(tc, ranges) do
    {base, bits} = elem(ranges, field(tc, tuple_size(ranges) - 1))
    base + field(tc, (1 <<< bits) - 1)
  end

  defp generator(shape, draw) do
    %Generator{shape: shape, draw: fn tc -> TestCase.span(tc, shape, fn -> draw.(tc) end) end}
  end

  def ipv4, do: generator(:ipv4, &v4/1)

  def ipv4(base, prefix) when is_tuple(base) and tuple_size(base) == 4 and prefix in 0..32 do
    octets = Tuple.to_list(base)
    unless Enum.all?(octets, &(&1 in 0..255)), do: raise(ArgumentError, "invalid IPv4 address")
    low = :binary.decode_unsigned(:erlang.list_to_binary(octets))
    mask = (1 <<< (32 - prefix)) - 1
    if (low &&& mask) != 0, do: raise(ArgumentError, "network includes host bits")
    generator(:ipv4, fn tc -> unpack4(field(tc, low + mask, low)) end)
  end

  defp unpack4(x) do
    <<a, b, c, d>> = <<x::32>>
    {a, b, c, d}
  end

  defp v4(tc) do
    if field(tc, 1) == 0 do
      {field(tc, 255), field(tc, 255), field(tc, 255), field(tc, 255)}
    else
      unpack4(special(tc, @v4))
    end
  end

  def ipv6, do: generator(:ipv6, &v6/1)
  def ip, do: generator(:ip, fn tc -> if field(tc, 1) == 0, do: v4(tc), else: v6(tc) end)

  defp v6(tc) do
    x = if field(tc, 1) == 0, do: words(tc), else: special(tc, @v6)
    for(<<(part::16 <- <<x::128>>)>>, do: part) |> List.to_tuple()
  end

  def uuid(opts) do
    opts = Keyword.validate!(opts, version: nil, allow_nil: false)
    version = opts[:version]
    allow_nil = opts[:allow_nil]

    unless is_boolean(allow_nil) and (is_nil(version) or (version in 1..5 and not allow_nil)),
      do: raise(ArgumentError, "UUID versions 1..5 exclude nil")

    generator(:uuid, fn tc ->
      if allow_nil and TestCase.generate_raw!(tc, %{type: :boolean, p: 0.1, labels: []}) do
        <<0::128>>
      else
        bits = words(tc)

        if version do
          <<a::48, _::4, b::12, _::2, c::62>> = <<bits::128>>
          <<a::48, version::4, b::12, 2::2, c::62>>
        else
          <<max(1, bits)::128>>
        end
      end
    end)
  end
end
