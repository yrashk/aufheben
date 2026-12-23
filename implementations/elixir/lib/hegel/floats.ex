defmodule Hegel.Floats do
  @moduledoc false
  import Bitwise
  import Hegel.Stream, only: [word: 1, unit: 1, pick: 2, width: 1, index: 2, between: 3]
  # The sentinel is strictly outside binary64. It participates in interval
  # comparisons only. Non-finite public values retain all 64 bits.
  @inf 1 <<< 1024
  @exp 0x7FF0000000000000
  @sign 1 <<< 63
  @mask (1 <<< 52) - 1
  @max64 1.7976931348623157e308

  def bits({:ieee, n}), do: n

  def bits(x) do
    <<n::64>> = <<x::float>>
    n
  end

  def real(n) do
    case <<n::64>> do
      <<x::float>> -> x
      _ -> {:ieee, n}
    end
  end

  defp raw(64, x), do: bits(x)

  defp raw(32, x) do
    <<n::32>> = <<x::float-32>>
    n
  end

  defp value(64, n), do: real(n)

  defp value(32, n) do
    case <<n::32>> do
      <<x::float-32>> -> x
      _ -> {:ieee, @exp ||| (n >>> 31) <<< 63}
    end
  end

  defp wire(x) when x == -@inf, do: {:ieee, @exp ||| @sign}
  defp wire(@inf), do: {:ieee, @exp}
  defp wire(x), do: x
  defp bound(nil, default, _), do: default

  defp bound(x, _, w) when is_number(x) do
    v = x * 1.0
    if value(w, raw(w, v)) !== v, do: raise(ArgumentError, "inexact float bound")
    v
  end

  defp pow(k), do: real((k + 1023) <<< 52)

  defp above(w, x) do
    index = if x == 0, do: 1, else: raw(w, x) + if(x < 0, do: -1, else: 1)

    case value(w, index) do
      {:ieee, _} -> raise ArgumentError, "empty float interval"
      v -> v
    end
  end

  def generator(opts) do
    opts =
      Keyword.validate!(opts,
        width: 64,
        min_value: nil,
        max_value: nil,
        ieee: false,
        exclude_min: false,
        exclude_max: false
      )

    for key <- [:ieee, :exclude_min, :exclude_max] do
      unless is_boolean(opts[key]), do: raise(ArgumentError, "expected boolean option")
    end

    for key <- [:min_value, :max_value] do
      unless is_nil(opts[key]) or is_number(opts[key]),
        do: raise(ArgumentError, "expected numeric bound")
    end

    w = opts[:width]

    {e, m, largest} =
      case w do
        32 -> {127, 23, value(32, 0x7F7FFFFF)}
        64 -> {1023, 52, @max64}
        _ -> raise ArgumentError, "float width must be 32 or 64"
      end

    limit = if opts[:ieee], do: @inf, else: largest
    a = bound(opts[:min_value], -limit, w)
    b = bound(opts[:max_value], limit, w)
    a = if opts[:exclude_min] and opts[:min_value] != nil, do: above(w, a), else: a
    b = if opts[:exclude_max] and opts[:max_value] != nil, do: -above(w, -b), else: b
    if a > b or (a === +0.0 and b === -0.0), do: raise(ArgumentError, "invalid float interval")
    normal = pow(1 - e)
    tiny = value(w, 1)
    s = if a < normal and b > -normal, do: tiny, else: normal
    nan = a == -@inf and b == @inf

    d = %{
      w: w,
      e: e,
      m: m,
      max: largest,
      lo: a,
      hi: b,
      tiny: tiny,
      normal: normal,
      snm: s,
      nan: nan
    }

    c = %{
      min_value: wire(a),
      max_value: wire(b),
      allow_nan: nan,
      allow_infinity: a == -@inf or b == @inf,
      smallest_nonzero_magnitude: s
    }

    Hegel.Collections.grouped(:float, fn tc ->
      x = Hegel.TestCase.sized(tc, "float", c, &sample(d, &1), &valid?(d, &1))
      project(d, x)
    end)
  end

  defp project(%{w: 32} = d, x) when is_float(x) do
    case value(32, raw(32, x)) do
      {:ieee, _} ->
        lo = max(d.lo, -d.max)
        hi = min(d.hi, d.max)
        value(32, raw(32, lo + (hi - lo) * ((bits(x) &&& @mask) / @mask)))

      v ->
        v
    end
  end

  defp project(_, x), do: x

  defp valid?(d, {:ieee, n}) when (n &&& @mask) != 0, do: d.nan
  defp valid?(d, {:ieee, n}) when (n &&& @sign) != 0, do: d.lo == -@inf
  defp valid?(d, {:ieee, _}), do: d.hi == @inf

  defp valid?(d, x) when is_float(x) do
    d.lo <= x and x <= d.hi and
      cond do
        x === -0.0 -> d.lo !== +0.0
        x === +0.0 -> d.hi !== -0.0
        true -> abs(x) >= d.snm
      end
  end

  defp valid?(_, _), do: false

  defp simplest(d) do
    cond do
      d.lo > 0 -> positive(max(d.lo, d.snm), d.hi)
      d.hi < 0 -> -positive(max(-d.hi, d.snm), -d.lo)
      d.hi == 0 -> d.hi
      true -> 0.0
    end
  end

  defp positive(a, b) do
    if ceil(a) <= b, do: ceil(a) * 1.0, else: clear(bits(a), bits(b))
  end

  defp clear(a, b) when (b &&& @mask) != 0 and (b &&& b - 1) >= a, do: clear(a, b &&& b - 1)
  defp clear(_, b), do: real(b)

  defp flip(r), do: word(r) >= @sign

  defp pool(d, r, xs) do
    case xs |> Enum.filter(&valid?(d, &1)) |> Enum.uniq() do
      [] -> nil
      ys -> pick(r, ys)
    end
  end

  defp signed(d, r, f) do
    negative = flip(r)

    Enum.find_value([negative, not negative], fn neg ->
      a = max(d.snm, if(neg, do: -d.hi, else: d.lo))
      b = min(@max64, if(neg, do: -d.lo, else: d.hi))

      if a <= b do
        case f.(a, b) do
          nil -> nil
          x when neg -> -x
          x -> x
        end
      end
    end)
  end

  defp band_sample(d, r, low, high) do
    signed(d, r, fn a, b ->
      l = bits(max(a, low))
      h = bits(min(b, high))

      if l <= h do
        base = between(r, l >>> 52, h >>> 52) <<< 52
        real(between(r, max(base, l), min(base + @mask, h)))
      end
    end)
  end

  defp integral(d, r, half) do
    shift = if half, do: 0.5, else: 0.0

    signed(d, r, fn a, b ->
      l = max(if(half, do: 0, else: 1), ceil(a - shift))
      h = min(if(half, do: (1 <<< d.m) - 1, else: 1 <<< (d.m + 1)), floor(b - shift))

      if l <= h do
        k = width(l) + index(r, width(h) - width(l) + 1)
        between(r, max(l, (1 <<< k) >>> 1), min(h, (1 <<< k) - 1)) + shift
      end
    end)
  end

  defp edge(d, r, one?) do
    signed(d, r, fn a, b ->
      l = raw(d.w, a)
      h = raw(d.w, min(b, d.max))

      if one? do
        one = raw(d.w, 1.0)
        span = 1 <<< (d.m - 1 - index(r, d.m))
        sides = [{one, one + span - 1}, {one - 2 * span + 1, one - 1}]
        sides = if flip(r), do: Enum.reverse(sides), else: sides

        Enum.find_value(sides, fn {x, y} ->
          if max(l, x) <= min(h, y), do: value(d.w, between(r, max(l, x), min(h, y)))
        end)
      else
        first = max(1, (l + (1 <<< d.m) - 1) >>> d.m)
        last = h >>> d.m

        if first <= last do
          v = between(r, first, last) <<< d.m
          value(d.w, if(flip(r) and v > l, do: v - 1, else: v))
        end
      end
    end)
  end

  defp odd(r), do: 2 * between(r, 1, 500) + 1

  defp fraction(d, r) do
    decimal = flip(r)
    q = if decimal, do: Integer.pow(10, 1 + index(r, 8)), else: odd(r)
    n = between(r, 1, if(decimal, do: 100 * q, else: 300))
    n = if rem(n, if(decimal, do: 5, else: q)) == 0, do: n + 1, else: n
    x = if flip(r), do: -n / q, else: n / q

    cond do
      valid?(d, x) ->
        x

      valid?(d, -x) ->
        -x

      is_float(d.lo) and is_float(d.hi) ->
        try do
          range = d.hi - d.lo
          den = odd(r)
          d.lo + range * (between(r, 1, den - 1) / den)
        rescue
          ArithmeticError -> nil
        end

      true ->
        nil
    end
  end

  defp successor(d, x) when x == -@inf, do: -d.max
  defp successor(%{w: 64}, x) when x === -0.0, do: 0.0
  defp successor(d, x) when x == 0, do: d.tiny

  defp successor(d, x) do
    case value(d.w, raw(d.w, x) + if(x < 0, do: -1, else: 1)) do
      {:ieee, _} -> @inf
      v -> v
    end
  end

  defp category(0, d, r) do
    pool(d, r, [
      wire(d.lo),
      wire(d.hi),
      wire(successor(d, d.lo)),
      wire(d.lo + 1),
      wire(d.hi - 1),
      wire(-successor(d, -d.hi))
    ])
  end

  defp category(1, d, r), do: band_sample(d, r, d.normal, real(bits(0.1) - 1))
  defp category(2, d, r), do: band_sample(d, r, d.tiny, d.normal - d.tiny)
  defp category(3, d, r), do: edge(d, r, true)
  defp category(i, d, r) when i in [4, 5], do: integral(d, r, i == 5)
  defp category(6, d, r), do: band_sample(d, r, pow(d.e), d.max)

  defp category(i, d, r) when i in [7, 8] do
    k = if i == 7, do: div(1 + d.e, 2), else: div(1 - d.e, 2)
    band_sample(d, r, pow(k - if(i == 7, do: 1, else: 2)), real(bits(pow(k + 1)) - 1))
  end

  defp category(9, %{nan: true}, r) do
    sign = word(r) &&& @sign
    payload = if flip(r), do: 1 <<< 51, else: between(r, 1, @mask)
    {:ieee, sign ||| @exp ||| payload}
  end

  defp category(10, d, r), do: pool(d, r, [wire(@inf), wire(-@inf)])
  defp category(11, d, r), do: pool(d, r, [d.max, -d.max])
  defp category(12, d, r), do: pool(d, r, [pow(d.m + 1), -pow(d.m + 1)])
  defp category(13, d, r), do: pool(d, r, [0.0, -0.0])
  defp category(14, d, r), do: edge(d, r, false)
  defp category(15, d, r), do: fraction(d, r)
  defp category(_, _, _), do: nil

  defp sample(d, nil), do: simplest(d)

  defp sample(d, {r, _}) do
    u = unit(r)
    i = Hegel.Stream.float_weights(r) |> Enum.scan(&+/2) |> Enum.find_index(&(u < &1))
    x = category(i, d, r)

    cond do
      valid?(d, x) -> x
      flip(r) -> band_sample(d, r, d.snm, @max64) || linear(d, r)
      true -> linear(d, r)
    end
  end

  defp linear(d, r) do
    t = unit(r)
    x = max(d.lo, -@max64) * (1 - t) + min(d.hi, @max64) * t
    if valid?(d, x), do: x, else: simplest(d)
  end
end
