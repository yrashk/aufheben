defmodule Hegel.Stream do
  @moduledoc false
  import Bitwise
  @mask (1 <<< 64) - 1
  @step 0x9E3779B97F4A7C15

  def root(seed) do
    for i <- 1..4 do
      x = seed + i * @step &&& @mask
      y = bxor(x, x >>> 30) * 0xBF58476D1CE4E5B9 &&& @mask
      z = bxor(y, y >>> 27) * 0x94D049BB133111EB &&& @mask
      bxor(z, z >>> 31)
    end
    |> List.to_tuple()
  end

  defp rot(x, n), do: (x <<< n ||| x >>> (64 - n)) &&& @mask

  defp next({a, b, c, d}) do
    out = rot(a + d &&& @mask, 23) + a &&& @mask
    c = bxor(c, a)
    d = bxor(d, b)
    {out, {bxor(a, d), bxor(b, c), bxor(c, b <<< 17 &&& @mask), rot(d, 45)}}
  end

  # Only the child is mutable, scoped to a single callback in the owning process.
  def child(parent, ref) do
    {xs, parent} = Enum.map_reduce(1..4, parent, fn _, s -> next(s) end)
    Process.put({__MODULE__, ref}, List.to_tuple(xs))
    weights = Enum.map([0.08, 0.8, 0.12, 2.2], &gamma(ref, &1))
    total = Enum.sum(weights)

    floats =
      for i <- 0..16 do
        shape =
          cond do
            i == 16 -> 4.0
            i in 9..13 -> 0.125
            true -> 0.25
          end

        gamma(ref, shape)
      end

    sum = Enum.sum(floats)
    Process.put({__MODULE__, ref, :floats}, Enum.map(floats, &(&1 / sum)))
    {{ref, Enum.map(weights, &(&1 / total))}, parent}
  end

  # Cloning spends four words on the owner but inherits its sampled
  # distribution. Only the root of a new example samples fresh weights.
  def clone(nil, _), do: nil

  def clone({parent, weights}, ref) do
    words = for _ <- 1..4, do: word(parent)
    Process.put({__MODULE__, ref}, List.to_tuple(words))
    Process.put({__MODULE__, ref, :floats}, float_weights(parent))
    {ref, weights}
  end

  def float_weights(ref), do: Process.get({__MODULE__, ref, :floats})

  def close(ref) do
    Process.delete({__MODULE__, ref, :floats})
    Process.delete({__MODULE__, ref})
  end

  @doc false
  def word(ref) do
    {w, s} = next(Process.get({__MODULE__, ref}))
    Process.put({__MODULE__, ref}, s)
    w
  end

  @doc false
  def unit(ref), do: (word(ref) >>> 11) / 9_007_199_254_740_992
  defp gamma(r, shape) when shape < 1, do: gamma(r, shape + 1) * :math.pow(unit(r), 1 / shape)

  defp gamma(r, shape) do
    d = shape - 1 / 3
    x = :math.sqrt(-2 * :math.log(1 - unit(r))) * :math.cos(2 * :math.pi() * unit(r))
    t = 1 + 1 / :math.sqrt(9 * d) * x

    if t > 0 do
      v = t * t * t
      u = unit(r)

      if u < 1 - 0.0331 * x * x * x * x or u == 0 or
           :math.log(u) < 0.5 * x * x + d * (1 - v + :math.log(v)),
         do: d * v,
         else: gamma(r, shape)
    else
      gamma(r, shape)
    end
  end

  # A recursive generator draws its target uniformly, even for a singleton.
  def uniform_target(nil, _), do: 2

  def uniform_target({r, _}, maximum), do: between(r, 2, maximum)

  def between(r, low, high) do
    size = high - low + 1
    product = word(r) * size

    product =
      if (product &&& @mask) > (1 <<< 64) - size,
        do: product + ((word(r) * size) >>> 64),
        else: product

    low + (product >>> 64)
  end

  def continue_list({r, _}, p) do
    cutoff = max(1, min(255, trunc(256 * (1 - p))))
    (word(r) &&& 255) >= cutoff
  end

  def coin({r, _}, p), do: word(r) < trunc(p * (1 <<< 64))

  def copy_pair(root, nodes, groups) do
    ref = make_ref()
    Process.put({__MODULE__, ref}, root)

    try do
      indices = pick(ref, groups)
      i = pick(ref, indices)
      j = pick(ref, List.delete(indices, i))
      {a, b} = min(i, j)
      {c, d} = max(i, j)
      # Empty or incompatible spans spend an attempt without a direction word.
      if a < b and c < d and Enum.at(nodes, a).constraints == Enum.at(nodes, c).constraints do
        xs = Enum.map(nodes, &Hegel.Tape.value/1)

        tape =
          if d <= b do
            Enum.take(xs, c) ++ Enum.drop(xs, a)
          else
            copy =
              if word(ref) >= 1 <<< 63,
                do: Enum.slice(xs, a, b - a),
                else: Enum.slice(xs, c, d - c)

            Enum.take(xs, a) ++ copy ++ Enum.slice(xs, b, c - b) ++ copy ++ Enum.drop(xs, d)
          end

        {tape, Process.get({__MODULE__, ref})}
      else
        {nil, Process.get({__MODULE__, ref})}
      end
    after
      close(ref)
    end
  end

  @doc false
  def pick(r, pool), do: Enum.at(pool, index(r, length(pool)))

  @doc false
  def index(r, n) do
    x = n * (word(r) >>> 32)
    y = if (x &&& 0xFFFFFFFF) > 0x100000000 - n, do: x + ((n * (word(r) >>> 32)) >>> 32), else: x
    y >>> 32
  end

  @special (Enum.to_list(-8..8) ++
              Enum.flat_map(4..13, fn i ->
                x = 1 <<< i
                [x, x - 1, -x, 1 - x]
              end) ++
              Enum.flat_map([15, 31, 63], fn i ->
                x = 1 <<< i
                [-x, x - 1]
              end))
           |> Enum.uniq()
           |> Enum.sort()
  @landmarks Enum.map(16..65, &(1 <<< &1)) ++
               Enum.map(5..19, &Integer.pow(10, &1)) ++
               Enum.map(9..20, &Enum.product(1..&1)) ++
               [510_510, 6_469_693_230, 304_250_263_527_210, 32_589_158_477_190_044_730]
  @diffuse for(n <- @landmarks, d <- -1..1, s <- [-1, 1], do: s * (n + d))
           |> Enum.uniq()
           |> Enum.sort()
  @edge 0.4544300216602538
  @beta 0.09113995667949251
  @alpha 1.5128493557095921
  @right 0.6996197804195076
  @ln2 :math.log(2)

  defp cdf(x) when abs(x) <= 256, do: @edge + @beta * ((x + 256) / 512)

  defp cdf(x) do
    z = :math.log2(1 + abs(x)) / 13
    outer = 0.5 + if(x < 0, do: -0.5, else: 0.5) * (z / :math.sqrt(2 + z * z))
    if x < 0, do: @alpha * outer, else: @edge + @beta + @alpha * (outer - @right)
  end

  # SunPro positive-tail reduction. See LICENSE.expm1.
  defp expm1(v) do
    k = round(v * 1.4426950408889634)
    hi = v - k * 0.6931471803691238
    lo = k * 1.9082149292705877e-10
    x = hi - lo
    c = hi - x - lo
    h = 0.5 * x * x

    poly =
      Enum.reduce(
        [
          -2.0109921818362437e-7,
          4.008217827329362e-6,
          -7.936507578674879e-5,
          0.0015873015872548146,
          -0.03333333333333313,
          1.0
        ],
        0.0,
        fn a, y -> a + h * y end
      )

    t = 3.0 - poly * 0.5 * x
    e = x * (h * ((poly - t) / (6.0 - x * t)) - c) - c - h
    scale = :math.pow(2, k)

    cond do
      k > 56 -> (x - e + 1.0) * scale - 1.0
      k < 20 -> (x - e + (1.0 - 1.0 / scale)) * scale
      true -> (x - (e + 1.0 / scale) + 1.0) * scale
    end
  end

  defp sample(r, a, b) do
    u = a + unit(r) * (b - a)

    if u > @edge and u < @edge + @beta do
      round(-256 + 512 * ((u - @edge) / @beta))
    else
      p = if u <= @edge, do: u / @alpha, else: @right + (u - @edge - @beta) / @alpha
      y = 13 * ((2 * p - 1) / :math.sqrt(2 * p * (1 - p)))
      round(expm1(abs(y) * @ln2)) * if(y < 0, do: -1, else: 1)
    end
  end

  def width(0), do: 0
  def width(n) when n < 0, do: width(bnot(n))
  def width(n), do: byte_size(Integer.to_string(n, 2))

  defp product(r, n) do
    low = word(r)
    (low + (word(r) <<< 64)) * n
  end

  defp uniform(r, n) do
    size = 1 <<< 128
    x = product(r, n)
    y = if rem(x, size) > size - n, do: x + (product(r, n) >>> 128), else: x
    y >>> 128
  end

  defp random_bytes(r, bits, room) do
    x = Enum.reduce(0..(bits - 1)//8, 0, fn i, n -> n ||| (word(r) >>> 32 &&& 255) <<< i end)
    n = x &&& (1 <<< bits) - 1
    if n <= room, do: n, else: random_bytes(r, bits, room)
  end

  defp large(r, lo, hi) do
    center = min(hi, max(lo, 0))
    left = center - lo
    right = hi - center
    span = max(left, right)
    upper = cdf(min(span, 1.7976931348623157e308) + 0.5)
    bits = min(width(span), width(sample(r, cdf(-0.5), upper)))

    n =
      if bits == 0 do
        0
      else
        floor = 1 <<< (bits - 1)
        room = min(floor - 1, span - floor)
        floor + random_bytes(r, width(room), room)
      end

    if n <= left and (n > right or word(r) >= 1 <<< 63), do: center - n, else: center + n
  end

  def integer(_, lo, lo), do: lo
  def integer(nil, lo, hi), do: min(hi, max(0, lo))

  def integer({r, [a, b, c, _]}, lo, hi) do
    u = unit(r)
    span = hi - lo
    big = max(width(lo), width(hi)) > 127
    within = fn x -> lo <= x and x <= hi end
    special = Enum.filter(@special, within)

    pool =
      cond do
        not big and span < 256 ->
          xs =
            ([lo, hi] ++ special ++ Enum.filter(@diffuse, within)) |> Enum.uniq() |> Enum.sort()

          if u < min(0.5, 0.01 * length(xs)), do: xs, else: []

        u < a ->
          Enum.uniq([lo, hi, lo + 1, hi - 1])

        u < a + b and special != [] ->
          special

        u < a + b + c and big ->
          for(i <- 1..min(128, width(span)), s <- [-1, 1], x = s * (1 <<< i), within.(x), do: x)
          |> Enum.sort()

        u < a + b + c ->
          Enum.filter(@diffuse, within)

        true ->
          []
      end

    cond do
      pool != [] ->
        pick(r, pool)

      big ->
        large(r, lo, hi)

      true ->
        lower = cdf(lo - 0.5)
        upper = cdf(hi + 0.5)

        if upper - lower < 1.0e-13,
          do: lo + uniform(r, span + 1),
          else: sample(r, lower, upper) |> max(lo) |> min(hi)
    end
  end
end
