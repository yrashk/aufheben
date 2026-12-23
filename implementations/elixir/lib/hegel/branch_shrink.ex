defmodule Hegel.BranchShrink do
  @moduledoc false
  import Bitwise
  alias Hegel.Shrink

  # Sibling values occupy creation-order slots, independently of which
  # child the callback reads first. Cache only complete two-child trials.
  def siblings(a, b, evaluate) do
    initial = {a.value, b.value}
    bounds = [a.constraints, b.constraints]
    ref = make_ref()
    Process.put(ref, %{initial => true})

    try do
      interrupt = fn pair -> evaluate.(siblings_tape(pair), false) end

      descend = fn pair ->
        Enum.reduce(Enum.with_index(bounds), pair, fn {c, i}, xs ->
          probe = fn value, eligible ->
            candidate = put_elem(xs, i, value)
            cache = Process.get(ref)

            Map.get_lazy(cache, candidate, fn ->
              fails = evaluate.(siblings_tape(candidate), eligible)
              Process.put(ref, Map.put(cache, candidate, fails))
              fails
            end)
          end

          cut = fn _ -> interrupt.(put_elem(xs, i, nil)) end
          best = Shrink.integer(c.min_value, c.max_value, elem(xs, i), probe, {:sibling, cut})
          put_elem(xs, i, best)
        end)
      end

      structural(initial, bounds, Process.get(ref), interrupt, true)
      best = converge(initial, descend)

      if best != initial do
        descend.(best)
        structural(best, bounds, Process.get(ref), interrupt, false)
      end

      siblings_tape(best)
    after
      Process.delete(ref)
    end
  end

  defp converge(values, pass) do
    next = pass.(values)
    if next == values, do: next, else: converge(next, pass)
  end

  defp siblings_tape(pair), do: for(x <- Tuple.to_list(pair), do: {:clone, List.wrap(x)})
  defp center(c), do: max(c.min_value, min(c.max_value, 0))

  defp structural({x, y}, [a, b], seen, cut, first) do
    # On the first deletion the donor's index is resolved against the
    # receiver's interval before checking for a previously tried prefix.
    prefix =
      if first and y not in a.min_value..a.max_value do
        origin = center(a)

        cond do
          y == center(b) or a.min_value == a.max_value -> origin
          origin < a.max_value -> origin + 1
          true -> origin - 1
        end
      else
        y
      end

    unless Enum.any?(seen, fn {{v, _}, _} -> v == prefix end) do
      cut.({y})
      cut.({y})
    end

    if x == y, do: cut.({nil, nil})
    cut.({nil, nil})
    cut.({nil, y})
    cut.({x, nil})
  end

  # Two integer draws in the same leaf use a common signed ordering. Keep
  # offsets exact even when the restored value exceeds a machine word.
  def pair([a, b], depth, evaluate) do
    c = a.constraints
    origin = center(c)
    sign = direction(c.max_value)

    {low, high} =
      if sign < 0,
        do: {0, origin - c.min_value},
        else: {c.min_value - origin, c.max_value - origin}

    second = if c.min_value == 0, do: b.constraints.max_value, else: high
    initial = {sign * (a.value - origin), sign * (b.value - origin)}
    tape = fn xs -> Shrink.nest(depth, Enum.map(xs, &(origin + sign * &1))) end
    ref = make_ref()

    Process.put(ref, %{
      best: initial,
      checkpoint: initial,
      changed: {false, false},
      improvements: 0,
      cache: %{initial => true}
    })

    ctx = %{
      ref: ref,
      low: low,
      high: high,
      second: second,
      reflected: sign < 0,
      trial: fn xs, eligible -> evaluate.(tape.(xs), eligible) end
    }

    interrupt = fn level -> evaluate.(Shrink.nest(level, []), false) end

    try do
      Shrink.descend(0, {depth, interrupt}, passes(ctx), fn -> best(ctx) end)
      tape.(Tuple.to_list(best(ctx)))
    after
      Process.delete(ref)
    end
  end

  defp direction(x), do: if(x < 0, do: -1, else: 1)
  defp best(c), do: Process.get(c.ref).best
  defp slot(c, i), do: elem(best(c), i)
  defp limit(c, 0), do: c.high - c.low
  defp limit(c, 1), do: c.second - c.low
  defp position(c, x), do: Shrink.position(x, c.low, c.high)
  defp at(c, j), do: Shrink.at(j, c.low, c.high)
  defp rank({x, y}), do: {Shrink.rank(x), Shrink.rank(y)}

  defp attempt(c, {x, y} = pair, mode \\ :reduce) do
    s = Process.get(c.ref)
    better = rank(pair) < rank(s.best)

    if s.improvements >= 500 or x not in c.low..c.high or y not in c.low..c.second or
         (not better and mode == :reduce) do
      false
    else
      cache = if mode == :continuation, do: Map.delete(s.cache, pair), else: s.cache
      fail = Map.get_lazy(cache, pair, fn -> c.trial.([x, y], better) end)
      s = %{s | cache: Map.put(cache, pair, fail)}

      if fail and better do
        {a, b} = s.checkpoint
        {f, g} = s.changed

        Process.put(c.ref, %{
          s
          | best: pair,
            improvements: s.improvements + 1,
            changed: {f or x != a, g or y != b}
        })
      else
        Process.put(c.ref, s)
      end

      fail and better
    end
  end

  defp replace(c, i, x), do: slot(c, i) == x or attempt(c, put_elem(best(c), i, x))

  defp offset(c) do
    {x, y} = best(c)

    if Process.get(c.ref).changed == {true, true} and x != 0 and y != 0 do
      for sign <- [1, -1], sign > 0 or c.low < 0 do
        Shrink.search(fn k ->
          k <= min(abs(x), abs(y)) and
            attempt(c, {sign * (x - direction(x) * k), sign * (y - direction(y) * k)})
        end)
      end

      Process.put(c.ref, %{Process.get(c.ref) | checkpoint: best(c), changed: {false, false}})
    end
  end

  defp duplicates(c) do
    {a, b} = best(c)

    if a == b and a != 0 do
      attempt(c, {0, 0})
      x = slot(c, 0)

      Shrink.search(fn k ->
        v = direction(x) * (abs(x) >>> k)
        attempt(c, {v, v})
      end)

      for step <- [2, 1], slot(c, 0) != 0 do
        Shrink.search(fn k ->
          v = slot(c, 0) - direction(x) * k * step
          attempt(c, {v, v})
        end)
      end
    end
  end

  defp trivial(c), do: for(i <- 0..1, do: replace(c, i, 0))

  defp reorder(c) do
    {x, y} = best(c)

    if Shrink.rank(y) < Shrink.rank(x) do
      if x <= c.second do
        attempt(c, {y, x})
      else
        # Both primitive and direct spans can propose the invalid donor.
        Enum.any?(1..2, fn _ -> attempt(c, {y, min(1, c.second)}, :continuation) end)
      end
    end
  end

  defp deletions(c) do
    {x, y} = best(c)
    donor = if y > c.high, do: min(1, c.high), else: y
    for prefix <- [[], [donor], [x]], do: c.trial.(prefix, false)
    for width <- 8..1//-1, do: c.trial.(if(width == 1, do: [donor], else: []), false)
  end

  defp minimize(c) do
    for i <- 0..1 do
      magnitude = fn x ->
        win = replace(c, i, x) or (x > 0 and replace(c, i, -x))
        if win, do: offset(c)
        win
      end

      Shrink.minimize(fn -> slot(c, i) end, magnitude, &replace(c, i, &1))
    end
  end

  defp bisect(c) do
    unless c.reflected do
      for i <- 0..1, do: Shrink.bisect(0, slot(c, i), fn v -> not replace(c, i, v) end)
    end
  end

  # Move as much of the first value into the second as the sum predicate
  # and receiver's bounds permit.
  defp transfer(c) do
    {x, y} = best(c)

    unless x == 0 or attempt(c, {0, x + y}) do
      Shrink.bisect(0, abs(x), fn k ->
        v = direction(x) * k
        not attempt(c, {v, x + y - v})
      end)
    end
  end

  defp together(c) do
    {x, y} = best(c)

    Shrink.search(fn k ->
      k <= abs(x) and attempt(c, {x - direction(x) * k, y - direction(x) * k})
    end)
  end

  defp bump(c) do
    {x, y} = best(c)
    j = position(c, x)

    if j > 0 do
      if x < 0, do: attempt(c, {-x, -y})

      for a <- Enum.uniq([0, at(c, j - 1)]) do
        attempt(c, {a, y})
        attempt(c, {a, 0})
        n = limit(c, 1)

        unless Enum.any?([1, 2, 4], fn k ->
                 index = position(c, y) + k
                 index <= n and attempt(c, {a, at(c, index)})
               end) do
          for k <- [1, 2, 4, 8, 16, 32, 64, 128], k <= n do
            attempt(c, {a, at(c, k - 1)})
            attempt(c, {a, at(c, k)})
          end

          attempt(c, {a, at(c, n)})
        end
      end
    end
  end

  defp probe(c, i, j) do
    if j >= 0 and j <= limit(c, i), do: attempt(c, put_elem(best(c), i, at(c, j)), :probe)
  end

  defp shorten(c) do
    for i <- 0..1 do
      probe(c, i, position(c, slot(c, i)) + 1)
      probe(c, i, limit(c, i))
    end
  end

  defp mutate(c) do
    for i <- 0..1 do
      j = position(c, slot(c, i))

      for d <- 1..5 do
        probe(c, i, j + d)
        probe(c, i, j - d)
      end
    end
  end

  defp passes(c) do
    zero = fn ->
      attempt(c, {0, 0})
      Shrink.stable(fn -> best(c) end, fn -> trivial(c) end)
    end

    signs = fn ->
      for i <- 0..1 do
        replace(c, i, 0)
        if slot(c, i) < 0, do: replace(c, i, -slot(c, i))
      end
    end

    [
      fn -> duplicates(c) end,
      fn -> trivial(c) end,
      {:once, fn -> reorder(c) end},
      {:once, fn -> deletions(c) end},
      {:once, zero},
      {:once, signs},
      fn -> minimize(c) end,
      fn -> bisect(c) end,
      {:once, fn -> offset(c) end},
      fn -> transfer(c) end,
      {:once, fn -> together(c) end},
      {:once, fn -> bump(c) end},
      {:once, fn -> shorten(c) end},
      {:once, fn -> mutate(c) end}
    ]
  end
end
