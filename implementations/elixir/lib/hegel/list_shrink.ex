defmodule Hegel.ListShrink do
  @moduledoc false
  import Bitwise
  import Hegel.Shrink, only: [search: 1, bisect: 3, stable: 2, minimize: 3]
  alias Hegel.Stream

  # Only a single bounded list of nonnegative integers has this tape shape.
  def reduce(root, collection, high, nodes, evaluate) do
    values = Enum.map(nodes, & &1.value)
    xs = for %{type: "integer", value: x} <- nodes, do: x

    with {low, limit, p, grouped, n} when low < limit and n == length(nodes) <-
           collection,
         true <- values == tape(xs),
         true <-
           Enum.all?(
             Enum.take_every(tl(nodes), 2),
             &(&1.constraints.min_value == 0 and &1.constraints.max_value == high)
           ) do
      r = make_ref()

      Process.put(r, %{
        best: xs,
        checkpoint: xs,
        changed: MapSet.new(),
        seen: %{xs => true},
        partials: MapSet.new(),
        root: root,
        evaluate: evaluate,
        low: low,
        limit: limit,
        p: p,
        grouped: grouped,
        high: high
      })

      try do
        for i <- indices(xs), get(r, i) <= 10, do: replace(r, i, 0, :inspect)

        sweep(r, [
          &delete_pass/1,
          &duplicates/1,
          &simplify/1,
          &reorder/1,
          &chunks_pass/1,
          &binary/1,
          &bisect_pass/1,
          &offset/1,
          &transfer/1,
          &lower_together/1,
          &neighbors/1
        ])

        tape(best(r))
      after
        Process.delete(r)
      end
    else
      _ -> values
    end
  end

  defp indices(xs), do: 0..(length(xs) - 1)//1
  defp best(r), do: Process.get(r).best
  defp get(r, i), do: Enum.fetch!(best(r), i)
  defp repeat(r, f), do: stable(fn -> best(r) end, f)
  defp tape(xs), do: Enum.flat_map(xs, &[true, &1]) ++ [false]
  defp slots(xs), do: Enum.flat_map(xs, &[1, &1]) ++ [0]
  defp cut(xs, i, k), do: Enum.take(xs, i) ++ Enum.drop(xs, i + k)

  # A probe advances the parent stream even when it cannot improve the best
  # example. Cache hits consume no random words.
  defp attempt(r, xs, mode \\ :reduce) do
    s = Process.get(r)
    n = length(xs)
    better = {n, xs} < {length(s.best), s.best}

    if n < s.low or (not better and mode == :reduce) do
      false
    else
      eligible = better and mode != :inspect

      failed =
        if mode != :extend and Map.has_key?(s.seen, xs) do
          s.seen[xs]
        else
          if mode == :probe, do: child(r, fn _ -> :ok end)
          s.evaluate.(tape(xs), eligible)
        end

      current = Process.get(r)
      cached = %{current | seen: Map.put(current.seen, xs, failed)}
      win = eligible and failed

      if win do
        changed =
          if length(s.checkpoint) != n do
            MapSet.new()
          else
            for {x, i} <- Enum.with_index(xs),
                x != Enum.at(s.checkpoint, i),
                into: s.changed,
                do: i
          end

        Process.put(r, %{cached | changed: changed, best: xs})
      else
        Process.put(r, cached)
      end

      win
    end
  end

  defp child(r, f) do
    ref = make_ref()
    s = Process.get(r)

    try do
      {rng, root} = Stream.child(s.root, ref)
      Process.put(r, %{s | root: root})
      f.(rng)
    after
      Stream.close(ref)
    end
  end

  defp replace(r, i, x, mode \\ :reduce) do
    x == get(r, i) or
      (x >= 0 and x <= Process.get(r).high and attempt(r, List.replace_at(best(r), i, x), mode))
  end

  defp offset(r) do
    active = Enum.filter(Process.get(r).changed, &(get(r, &1) > 0))

    if length(active) > 1 do
      base = best(r)
      bound = Enum.min(Enum.map(active, &get(r, &1)))

      search(fn k ->
        k <= bound and
          attempt(r, Enum.with_index(base, fn x, i -> if i in active, do: x - k, else: x end))
      end)

      Process.put(r, %{Process.get(r) | changed: MapSet.new(), checkpoint: best(r)})
    end
  end

  defp binary(r) do
    repeat(r, fn ->
      for i <- indices(best(r)) do
        lower = fn x ->
          win = replace(r, i, x)
          if win, do: offset(r)
          win
        end

        minimize(fn -> get(r, i) end, lower, &replace(r, i, &1))
      end
    end)
  end

  defp interrupt(r, prefix) do
    s = Process.get(r)

    unless Enum.any?(s.seen, fn {xs, _} -> List.starts_with?(tape(xs), prefix) end) or
             Enum.any?(
               s.partials,
               &(length(&1) > length(prefix) and List.starts_with?(&1, prefix))
             ) do
      Process.put(r, %{s | partials: MapSet.put(s.partials, prefix)})
      s.evaluate.(prefix, false)
    end
  end

  defp delete(r, cursor, spans, previous \\ nil) do
    s = Process.get(r)
    i = div(cursor, spans)

    if i < length(s.best) do
      xs = List.delete_at(s.best, i)
      # A successful deletion can reach the minimum between two spans
      # at one index. Only an interrupted attempt marks that index visited.
      if length(s.best) > s.low do
        attempt(r, xs)
        delete(r, cursor + 1, spans, previous)
      else
        if previous != i, do: interrupt(r, List.replace_at(tape(xs), -1, true))
        delete(r, cursor + 1, spans, i)
      end
    end
  end

  defp group(r, places) do
    lower = fn x ->
      x >= 0 and
        attempt(r, Enum.with_index(best(r), fn v, i -> if i in places, do: x, else: v end))
    end

    lower.(0)
    v = get(r, hd(places))
    search(fn k -> lower.(v >>> k) end)
    for step <- [2, 1], do: search(fn k -> lower.(get(r, hd(places)) - step * k) end)
  end

  defp duplicates(r) do
    if length(best(r)) > 1 do
      attempt(r, [])

      repeat(r, fn ->
        old = best(r)

        for v <- Enum.uniq(old), v > 0 do
          places = for {x, i} <- Enum.with_index(old), x == v, do: i
          if length(places) > 1, do: group(r, places)

          if length(places) in 3..8 do
            for skip <- places,
                Enum.all?(places, &(get(r, &1) == v)),
                do: group(r, List.delete(places, skip))
          end
        end
      end)
    end
  end

  # Chunk edits operate on raw decisions, including continuation markers.
  defp raw(r, ts), do: read(r, ts, [], Process.get(r).low)
  defp read(r, [0 | _], acc, low) when length(acc) >= low, do: attempt(r, Enum.reverse(acc))
  defp read(r, [_, x | rest], acc, low), do: read(r, rest, [x | acc], low)

  defp read(r, partial, acc, _) do
    prefix = Enum.flat_map(Enum.reverse(acc), &[true, &1])
    interrupt(r, if(partial == [], do: prefix, else: prefix ++ [true]))
  end

  # The slot encoding turns true into 1. Parity restores the choice
  # type while forced positions are checked after finding the last match.
  defp repeat_cuts(r, ts) do
    %{low: low, limit: limit} = Process.get(r)

    forced =
      Enum.with_index(ts, fn _, i -> rem(i, 2) == 0 and (i < 2 * low or i == 2 * limit) end)

    4..1//-1
    |> Enum.flat_map(fn k ->
      ts
      |> Enum.chunk_every(k, 1, :discard)
      |> Enum.with_index()
      |> Enum.reduce({%{}, []}, fn {window, i}, {last, cuts} ->
        key = {rem(i, 2), window}
        j = last[key]
        updated = Map.put(last, key, i)

        if j != nil and Enum.slice(forced, j, k) == Enum.slice(forced, i, k) do
          {updated, [{j, i} | cuts]}
        else
          {updated, cuts}
        end
      end)
      |> elem(1)
    end)
    |> Enum.uniq()
    |> Enum.sort(:desc)
    |> Enum.each(fn {j, i} ->
      current = slots(best(r))
      if i <= length(current), do: raw(r, cut(current, j, i - j))
    end)
  end

  defp chunks(r) do
    ts = slots(best(r))
    n = length(ts)
    for k <- min(5, n - 1)..1//-1, i <- 0..(n - k), do: raw(r, cut(ts, i, k))

    for k <- min(8, n - 1)..1//-1, i <- (n - k - 1)..0//-1 do
      xs = cut(ts, i, k)
      raw(r, xs)
      if i > 0 and Enum.at(ts, i - 1) > 0, do: raw(r, List.update_at(xs, i - 1, &(&1 - 1)))
    end

    repeat_cuts(r, ts)
    ts = slots(best(r))
    clear(r, ts, length(ts), 0)
  end

  defp clear(_, _, 0, _), do: :ok
  defp clear(r, ts, k, i) when i + k > length(ts), do: clear(r, ts, div(k, 2), 0)

  defp clear(r, ts, k, i) do
    s = Process.get(r)

    if Enum.at(ts, i) == 0 do
      clear(r, ts, k, i + 1)
    else
      forced =
        Enum.any?(0..(s.low - 1)//1, fn j -> (2 * j) in i..(i + k - 1) end) or
          (i + k == length(ts) and length(s.best) == s.limit)

      unless forced,
        do: raw(r, Enum.with_index(ts, fn x, j -> if j in i..(i + k - 1), do: 0, else: x end))

      clear(r, ts, k, i + k)
    end
  end

  defp two(r, i, x, j, y) do
    y <= Process.get(r).high and
      attempt(r, best(r) |> List.replace_at(i, x) |> List.replace_at(j, y))
  end

  defp targets(x) when x > 1, do: [0, x - 1]
  defp targets(_), do: [0]

  defp partial(r, xs) do
    if length(xs) < Process.get(r).limit do
      ts = List.replace_at(slots(xs), -1, 1)
      for _ <- 1..3, do: raw(r, ts)
    end
  end

  defp coordinated(r, n) do
    s = Process.get(r)

    truncate = fn xs ->
      if attempt(r, xs) and length(best(r)) < n, do: throw({r, :shortened})
    end

    for i <- 0..(n - 1), j <- (i + 1)..min(n - 1, i + 3)//1 do
      a = get(r, i)
      b = get(r, j)
      search(fn k -> k <= min(a, b) and two(r, i, a - k, j, b - k) end)
    end

    if n < s.limit, do: truncate.(Enum.take(best(r), n - 1))

    for i <- 0..(n - 1) do
      truncate.(Enum.take(best(r), i))

      for x <- targets(get(r, i)), get(r, i) > 0 do
        replace(r, i, x)
        prefix = Enum.take(best(r), i) ++ [x]
        truncate.(prefix)
        if i == n - 1, do: partial(r, prefix)
      end
    end

    for i <- 0..(n - 2), get(r, i) > 0 do
      b = get(r, i + 1)

      for x <- targets(get(r, i)) do
        bump = fn y -> two(r, i, x, i + 1, y) end

        unless Enum.any?([1, 2, 4], &bump.(b + &1)) do
          for k <- [1, 2, 4, 8, 16, 32, 64, 128], k <= s.high do
            bump.(k - 1)
            bump.(k)
          end

          bump.(s.high)
        end
      end
    end

    for i <- 0..(n - 3)//1, get(r, i) > 0, x <- targets(get(r, i)) do
      truncate.(Enum.take(best(r), i) ++ [x, get(r, i + 1)])
    end

    if n < s.limit do
      for x <- targets(get(r, n - 2)), do: partial(r, List.replace_at(best(r), n - 2, x))
    end
  catch
    {^r, :shortened} -> :ok
  end

  defp transfer(r) do
    n = length(best(r))

    repeat(r, fn ->
      for gap <- 1..min(7, n - 1)//1, i <- (n - gap - 1)..0//-1 do
        j = i + gap
        total = get(r, i) + get(r, j)

        unless two(r, i, 0, j, total),
          do: bisect(0, get(r, i), fn x -> not two(r, i, x, j, total - x) end)
      end
    end)
  end

  defp lower_together(r) do
    n = length(best(r))
    s = Process.get(r)

    if n > 1 and Enum.sum(s.best) > s.high do
      coordinated(r, n)
    else
      if n > 0 do
        if n > 1 and n < s.limit, do: attempt(r, Enum.take(best(r), n - 1))
        for k <- 1..(length(best(r)) - 1)//1, do: attempt(r, Enum.take(best(r), k))

        for x <- targets(List.last(best(r))) do
          lowered = List.replace_at(best(r), -1, x)
          attempt(r, lowered)
          partial(r, lowered)
        end
      end
    end
  end

  defp extend(r, rng, xs, remaining) do
    s = Process.get(r)
    longer = xs ++ [Stream.integer(rng, 0, s.high)]

    cond do
      length(longer) == s.limit or not Stream.continue_list(rng, s.p) ->
        attempt(r, longer, :extend)

      remaining == 1 ->
        s.evaluate.(List.replace_at(tape(longer), -1, true), false)

      true ->
        extend(r, rng, longer, remaining - 1)
    end
  end

  defp delete_pass(r) do
    repeat(r, fn -> delete(r, 0, if(Process.get(r).grouped, do: 2, else: 1)) end)
  end

  defp simplify(r) do
    low = Process.get(r).low
    if low > 0, do: attempt(r, List.duplicate(0, low))
    repeat(r, fn -> for i <- indices(best(r)), do: replace(r, i, 0) end)
  end

  defp reorder(r) do
    if length(best(r)) > 1, do: attempt(r, Enum.sort(best(r)))
  end

  defp chunks_pass(r) do
    if length(best(r)) > 1, do: chunks(r)
  end

  defp bisect_pass(r) do
    repeat(r, fn ->
      for i <- indices(best(r)), do: bisect(0, get(r, i), fn x -> not replace(r, i, x) end)
    end)
  end

  defp neighbors(r) do
    for i <- indices(best(r)) do
      replace(r, i, get(r, i) + 1, :probe)
      replace(r, i, Process.get(r).high, :probe)
    end

    if best(r) != [] and length(best(r)) < Process.get(r).limit do
      child(r, fn rng -> extend(r, rng, best(r), 8) end)
    end

    for i <- indices(best(r)), d <- 1..5 do
      replace(r, i, get(r, i) + d, :inspect)
      replace(r, i, get(r, i) - d, :inspect)
    end
  end

  defp sweep(r, passes) do
    original = best(r)
    # Enum.sort_by is stable, preserving the previous order within each class.
    order =
      Enum.map(passes, fn pass ->
        before = best(r)
        pass.(r)

        rank =
          cond do
            length(best(r)) < length(before) -> 0
            best(r) != before -> 1
            true -> 2
          end

        {rank, pass}
      end)

    if best(r) != original do
      sweep(r, order |> Enum.sort_by(&elem(&1, 0)) |> Enum.map(&elem(&1, 1)))
    end
  end
end
