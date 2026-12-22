defmodule Hegel.Shrink do
  @moduledoc false
  import Bitwise
  import Hegel.Stream, only: [width: 1]

  # Work in signed distances from the simplest permitted integer.
  def integer(lo, hi, x, evaluate) do
    origin = max(lo, min(hi, 0))
    sign = if hi < 0, do: -1, else: 1
    {low, high} = if sign < 0, do: {0, hi - lo}, else: {lo - origin, hi - origin}
    start = sign * (x - origin)
    ref = make_ref()
    Process.put(ref, {start, %{start => true}})
    current = fn -> elem(Process.get(ref), 0) end

    try do
      attempt = fn y, probe ->
        {best, seen} = Process.get(ref)
        lower = rank(y) < rank(best)

        cond do
          y == best ->
            true

          y < low or y > high or (not lower and not probe) ->
            false

          true ->
            fails = Map.get_lazy(seen, y, fn -> evaluate.(origin + sign * y, lower) end)
            win = lower and fails
            Process.put(ref, {if(win, do: y, else: best), Map.put(seen, y, fails)})
            win
        end
      end

      reduce = &attempt.(&1, false)
      magnitude = fn y -> reduce.(y) or (y > 0 and reduce.(-y)) end

      neighbor = fn anchor, delta ->
        paired = min(-low, high)
        index = if abs(anchor) <= paired, do: rank(anchor), else: abs(anchor) + paired
        j = index + delta

        if j >= 0 and j <= high - low do
          n =
            cond do
              j > 2 * paired -> if high > -low, do: j - paired, else: paired - j
              rem(j, 2) == 1 -> div(j, 2) + 1
              true -> -div(j, 2)
            end

          attempt.(n, true)
        end
      end

      binary = fn -> if sign > 0, do: bisect(0, current.(), fn m -> not reduce.(m) end) end

      passes = [
        fn -> reduce.(0) end,
        fn -> if current.() < 0, do: reduce.(-current.()) end,
        fn -> minimize(current, magnitude, reduce) end,
        binary,
        fn ->
          before = current.()
          binary.()
          {best, seen} = Process.get(ref)
          y = if best > 0, do: best - 1, else: best + 1
          if before == best and best != 0 and not Map.has_key?(seen, y) do
            Process.put(ref, {best, Map.put(seen, y, evaluate.(origin + sign * y, false))})
          end
        end,
        fn ->
          neighbor.(current.(), 1)
          attempt.(if(high > -low, do: high, else: low), true)
        end,
        {:once,
         fn ->
           anchor = current.()

           for d <- 1..5 do
             neighbor.(anchor, d)
             neighbor.(anchor, -d)
           end
         end}
      ]

      schedule(passes, current)
      origin + sign * current.()
    after
      Process.delete(ref)
    end
  end

  defp rank(x), do: 2 * abs(x) - if(x > 0, do: 1, else: 0)

  defp schedule(passes, current) do
    {wins, idle} =
      Enum.split_with(passes, fn pass ->
        before = current.()

        case pass do
          {:once, f} -> f.()
          f -> stable(current, f)
        end

        current.() != before
      end)

    if wins != [], do: schedule(wins ++ idle, current)
  end

  defp stable(current, f) do
    before = current.()
    f.()
    if current.() != before, do: stable(current, f)
  end

  defp bisect(a, b, f) when b - a > 1 do
    m = a + div(b - a, 2)
    if f.(m), do: bisect(m, b, f), else: bisect(a, m, f)
  end

  defp bisect(_, _, _), do: :ok

  defp search(f, k \\ 1) do
    cond do
      f.(k) -> search(f, if(k < 5, do: k + 1, else: k * 2))
      k > 5 -> bisect(div(k, 2), k, f)
      true -> :ok
    end
  end

  defp minimize(current, mag, prefix) do
    size = fn -> abs(current.()) end
    mag.(0)
    mag.(1)
    x = size.()
    bits = width(x)
    search(fn k -> k < bits and mag.(x &&& (1 <<< (bits - k)) - 1) end)
    x = size.()

    if width(x) > 8 do
      mag.(x >>> (width(x) - 8))
      mag.(x &&& 255)
    end

    stable(size, fn ->
      x = size.()

      if x > 0 do
        search(fn k -> k < 128 and mag.(x >>> k) end)
        for d <- [3, 5, 7, 10], size.() >= d, do: mag.(div(size.(), d))
        factors(size.(), 2, size, mag)

        for d <- [10, 2], n = size.(), n > 0 do
          power = div(n, strip(n, d))
          if power > 1 and power < n, do: mag.(power)
        end

        for step <- [2, 1] do
          base = size.()
          search(fn k -> step * k <= base and mag.(base - step * k) end)
        end
      end
    end)

    bits = width(size.())
    if bits > 8, do: probe(current.(), bits, 2, 1, prefix)
  end

  defp strip(n, d) when n > 0 and rem(n, d) == 0, do: strip(div(n, d), d)
  defp strip(n, _), do: n

  defp factors(n, d, size, mag) when d > 1000 or d * d > n do
    if n > 7, do: mag.(div(size.(), n))
  end

  defp factors(n, d, size, mag) do
    q = strip(n, d)
    if q < n and d > 7, do: mag.(div(size.(), d))
    factors(q, d + 1, size, mag)
  end

  defp probe(x, bits, k, step, prefix) do
    if k < bits and not prefix.(div(x, 1 <<< (bits - k))) do
      step = if k >= 8 and (k &&& k - 1) == 0, do: div(k, 2), else: step
      probe(x, bits, k + step, step, prefix)
    end
  end
end
