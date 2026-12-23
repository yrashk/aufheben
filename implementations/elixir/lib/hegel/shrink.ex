defmodule Hegel.Shrink do
  @moduledoc false
  import Bitwise
  import Hegel.Stream, only: [width: 1]

  def cloned(nodes, evaluate), do: cloned(nodes, 0, evaluate)

  defp cloned([%{type: "clone", value: nodes}], depth, evaluate),
    do: cloned(nodes, depth + 1, evaluate)

  defp cloned([%{type: "integer", constraints: c, value: x}], depth, evaluate) do
    leaf = fn y, eligible -> evaluate.(nest(depth, [y]), eligible) end
    interrupt = fn level -> evaluate.(nest(level, []), false) end
    best = integer(c.min_value, c.max_value, x, leaf, {depth, interrupt})
    nest(depth, [best])
  end

  defp cloned(
         [%{type: "integer", constraints: a}, %{type: "integer", constraints: b}] = nodes,
         depth,
         evaluate
       )
       when depth > 0 and (a == b or (a.min_value == 0 and b.min_value == 0)) do
    Hegel.BranchShrink.pair(nodes, depth, evaluate)
  end

  defp cloned(
         [
           %{type: "clone", value: [%{type: "integer"} = a]},
           %{type: "clone", value: [%{type: "integer"} = b]}
         ],
         0,
         evaluate
       ),
       do: Hegel.BranchShrink.siblings(a, b, evaluate)

  defp cloned(nodes, depth, _), do: nest(depth, Enum.map(nodes, &Hegel.Tape.value/1))
  def nest(0, values), do: values
  def nest(n, values), do: nest(n - 1, [{:clone, values}])

  # Each singleton gets a direct deletion and eight chunk sizes. Failed
  # deletions are observable even when their prefixes are identical.
  defp deletions(0, _), do: :ok

  defp deletions(level, interrupt) do
    for _ <- 1..9, do: interrupt.(level)
  end

  def descend(level, {level, _}, passes, current), do: schedule(passes, current)

  def descend(level, {_, interrupt} = branch, passes, current) do
    schedule(
      [
        fn -> deletions(level, interrupt) end,
        fn -> interrupt.(level + 1) end,
        fn -> descend(level + 1, branch, passes, current) end
      ],
      current
    )
  end

  # Work in signed distances from the simplest permitted integer.
  def integer(lo, hi, x, evaluate, branch \\ nil) do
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
        j = position(anchor, low, high) + delta
        if j in 0..(high - low), do: attempt.(at(j, low, high), true)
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

      case branch do
        nil ->
          schedule(passes, current)

        {depth, interrupt} ->
          level = if depth == :sibling, do: 1, else: depth
          passes = List.insert_at(passes, 1, fn -> deletions(level, interrupt) end)

          if depth == :sibling,
            do: schedule(passes, current),
            else: descend(0, branch, passes, current)
      end

      origin + sign * current.()
    after
      Process.delete(ref)
    end
  end

  def rank(x), do: 2 * abs(x) - if(x > 0, do: 1, else: 0)

  # Alternate positive and negative distances until only one side remains.
  def position(x, low, high) do
    paired = min(-low, high)
    if abs(x) <= paired, do: rank(x), else: abs(x) + paired
  end

  def at(j, low, high) do
    paired = min(-low, high)

    cond do
      j > 2 * paired -> if low == 0 or high > -low, do: j - paired, else: paired - j
      rem(j, 2) == 1 -> div(j, 2) + 1
      true -> -div(j, 2)
    end
  end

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

  def stable(current, f) do
    before = current.()
    f.()
    if current.() != before, do: stable(current, f)
  end

  def bisect(a, b, f) when b - a > 1 do
    m = a + div(b - a, 2)
    if f.(m), do: bisect(m, b, f), else: bisect(a, m, f)
  end

  def bisect(_, _, _), do: :ok

  def search(f, k \\ 1) do
    cond do
      f.(k) -> search(f, if(k < 5, do: k + 1, else: k * 2))
      k > 5 -> bisect(div(k, 2), k, f)
      true -> :ok
    end
  end

  def minimize(current, mag, prefix) do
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

  # A fixed pair has two raw choices, no continuation markers. Track
  # observations separately so a cached probe can later become a reduction.
  def pair(high, [a, b], test) do
    r = make_ref()
    initial = {a, b}

    Process.put(r, %{
      improvements: 0,
      best: initial,
      checkpoint: initial,
      changed: {false, false},
      high: high,
      test: test,
      seen: %{initial => true}
    })

    try do
      for i <- 0..1, slot(r, i) <= 10, do: replace(r, i, 0, :inspect)
      attempt(r, {0, 0})
      sweep(r, false)
      Tuple.to_list(best(r))
    after
      Process.delete(r)
    end
  end

  defp best(r), do: Process.get(r).best
  defp slot(r, i), do: elem(best(r), i)

  defp replace(r, i, x, mode \\ :reduce),
    do: x == slot(r, i) or attempt(r, put_elem(best(r), i, x), mode)

  defp attempt(r, {x, y} = pair, mode \\ :reduce) do
    s = Process.get(r)
    better = pair < s.best

    if s.improvements >= 500 or min(x, y) < 0 or max(x, y) > s.high or
         (not better and mode == :reduce) do
      false
    else
      eligible = better and mode != :inspect
      failed = Map.get_lazy(s.seen, pair, fn -> s.test.([x, y], eligible) end)
      s = %{s | seen: Map.put(s.seen, pair, failed)}
      win = eligible and failed

      if win do
        {a, b} = s.checkpoint
        {f, g} = s.changed

        Process.put(r, %{
          s
          | improvements: s.improvements + 1,
            best: pair,
            changed: {f or x != a, g or y != b}
        })
      else
        Process.put(r, s)
      end

      win
    end
  end

  defp lower(r) do
    {a, b} = best(r)
    search(fn k -> k <= min(a, b) and attempt(r, {a - k, b - k}) end)
  end

  defp offset(r) do
    if Process.get(r).changed == {true, true} and min(slot(r, 0), slot(r, 1)) > 0 do
      lower(r)
      Process.put(r, %{Process.get(r) | checkpoint: best(r), changed: {false, false}})
    end
  end

  defp duplicates(r) do
    {a, b} = best(r)

    if a == b and a > 0 do
      attempt(r, {0, 0})

      search(fn k ->
        x = a >>> k
        attempt(r, {x, x})
      end)

      for step <- [2, 1] do
        search(fn k ->
          x = slot(r, 0) - step * k
          attempt(r, {x, x})
        end)
      end
    end
  end

  defp minimize_pair(r) do
    stable(fn -> best(r) end, fn ->
      for i <- 0..1 do
        mag = fn n ->
          win = replace(r, i, n)
          if win, do: offset(r)
          win
        end

        minimize(fn -> slot(r, i) end, mag, &replace(r, i, &1))
      end
    end)
  end

  defp redistribute(r) do
    stable(fn -> best(r) end, fn ->
      {x, y} = best(r)

      unless attempt(r, {0, x + y}) do
        bisect(0, x, fn m -> not attempt(r, {m, x + y - m}) end)
      end
    end)

    lower(r)
    {a, b} = best(r)
    high = Process.get(r).high

    for v <- [0, a - 1], a > 0 do
      attempt(r, {v, b})

      unless Enum.any?([1, 2, 4], fn k -> attempt(r, {v, b + k}) end) do
        for k <- [1, 2, 4, 8, 16, 32, 64, 128], k <= high do
          attempt(r, {v, k - 1})
          attempt(r, {v, k})
        end

        attempt(r, {v, high})
      end
    end
  end

  defp sweep(r, early) do
    original = best(r)
    if early, do: minimize_pair(r)
    stable(fn -> best(r) end, fn -> duplicates(r) end)
    zero = fn -> for i <- 0..1, do: replace(r, i, 0) end
    zero.()
    {a, b} = best(r)
    if attempt(r, {b, a}), do: zero.()
    tail = slot(r, 1)
    s = Process.get(r)
    # A known prefix suppresses both interrupted deletion attempts.
    unless s.improvements >= 500 or Enum.any?(s.seen, fn {{x, _}, _} -> x == tail end) do
      for _ <- 1..2, do: s.test.([tail], false)
    end

    before = best(r)
    unless early, do: minimize_pair(r)
    promote = before != best(r)
    for i <- 0..1, do: bisect(0, slot(r, i), fn m -> not replace(r, i, m) end)
    offset(r)
    redistribute(r)

    for i <- 0..1 do
      replace(r, i, slot(r, i) + 1, :probe)
      replace(r, i, s.high, :probe)
    end

    for i <- 0..1 do
      anchor = slot(r, i)

      for d <- 1..5 do
        replace(r, i, anchor + d, :probe)
        replace(r, i, anchor - d, :probe)
      end
    end

    if original != best(r), do: sweep(r, promote)
  end
end
