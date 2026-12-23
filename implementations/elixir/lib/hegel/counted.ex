defmodule Hegel.Counted do
  @moduledoc false
  alias Hegel.Stream

  # A length and its elements are separate draws. A shorter trial may
  # consume only a prefix, and a longer trial can run out of choices.
  def reduce(root, [n | xs] = initial, hi, sized, evaluate) do
    key = make_ref()
    c = %{key: key, n: n, xs: xs, hi: hi, sized: sized, evaluate: evaluate}
    Process.put(key, %{best: initial, root: root, seen: MapSet.new()})

    try do
      if n > 10, do: coarse(c, initial)

      cond do
        n == 0 or probe(c, [0], 0, n > 10).verdict == "fail" ->
          empty(c)

        hi <= 10 ->
          {k, prior} = shorten(c, 1, [])
          simplify(c, k, prior)
          neighbors(c, k)

        true ->
          :ok
      end

      Process.get(key).best
    after
      Process.delete(key)
    end
  end

  defp bound(%{sized: true, hi: hi}, k), do: div(hi, max(k, 1))
  defp bound(%{hi: hi}, _), do: hi
  defp zeros(k), do: [k | List.duplicate(0, k)]

  # Stream consumption depends on the allowed continuation, even when
  # a prefix already satisfies every draw. Keep only real failures.
  defp probe(c, prefix, extra \\ 0, adopt \\ false) do
    state = Process.get(c.key)
    ref = make_ref()
    {rng, root} = if extra > 0, do: Stream.child(state.root, ref), else: {nil, state.root}
    trial = c.evaluate.(ref, rng, prefix, length(prefix) + extra, adopt)

    best =
      if trial.verdict == "fail" and length(trial.values) == hd(trial.values) + 1,
        do: min(trial.values, state.best),
        else: state.best

    Process.put(c.key, %{state | root: root, best: best})
    trial
  end

  defp seen(c), do: Process.get(c.key).seen

  defp remember(c, tapes) do
    state = Process.get(c.key)
    Process.put(c.key, %{state | seen: Enum.into(tapes, state.seen)})
  end

  defp attempt(c, xs, adopt \\ false, extra \\ 0) do
    unless MapSet.member?(seen(c), xs) do
      remember(c, [xs])
      probe(c, xs, extra, adopt)
    end
  end

  defp coarse(c, initial) do
    for {v, i} <- Enum.with_index(initial),
        v in 1..10,
        do: probe(c, List.replace_at(initial, i, 0))

    Enum.reduce_while(Enum.uniq(initial), initial, fn v, best ->
      cond do
        v == 0 or Enum.count(best, &(&1 == v)) < 2 ->
          {:cont, best}

        v == c.n ->
          {:halt, best}

        true ->
          next = replace_all(best, v, 0)
          probe(c, next, 0, true)
          {:cont, next}
      end
    end)
  end

  defp empty(c) do
    for _ <- 1..if(c.n > 10, do: 2, else: 1) do
      if c.hi > 0 do
        for k <- Enum.uniq([1, c.hi]), do: probe(c, [k], 16)
      end

      for _ <- 1..6, k <- 2..min(c.hi - 1, 5)//1, k != c.n, do: probe(c, [k])
    end
  end

  # Try the surviving elements first, then three fresh continuations
  # at each shorter length that did not reproduce the failure.
  defp shorten(%{n: k}, k, prior), do: {k, prior}

  defp shorten(c, k, prior) do
    prefix = [k | Enum.take(c.xs, k)]

    if probe(c, prefix, 0, true).verdict == "fail" do
      {k, [prefix | prior]}
    else
      sampled = for _ <- 1..3, do: probe(c, [k], 16).values
      shorten(c, k + 1, sampled ++ [prefix | prior])
    end
  end

  defp simplify(%{xs: [x | _]} = c, 1, _) do
    remember(c, [[1, x]])
    if x != 0 and probe(c, [1, 0]).verdict == "pass" and x > 1 do
      # Dropping the count leaves an incomplete tape. The original
      # packet already predicts this overrun when its count equals x.
      if x != c.n, do: for(_ <- 1..2, do: probe(c, [x]))
      attempt(c, [1, 1], true)
    end
  end

  defp simplify(%{xs: [a, b | _]} = c, 2, prior) do
    limit = bound(c, 2)
    remember(c, prior)
    if a != 0, do: probe(c, [2, 0, b])
    if b != 0, do: probe(c, [2, a, 0])
    if a == 2, do: attempt(c, [1, 1])
    if a > 0 and b > 0, do: probe(c, [2, 0, 0], 0, true)
    for v <- [0, 1, 2, 4, 3, 7, 8, limit], v <= limit, do: attempt(c, [1, v])
    remember(c, [[2, a, 0], [2, 0, b]])
  end

  defp simplify(c, k, prior) do
    limit = bound(c, k)
    remember(c, [[c.n | c.xs] | prior])
    start = [k | Enum.take(c.xs, k)]
    for i <- 1..k, do: attempt(c, List.replace_at(start, i, 0))
    grouped = duplicates(c, start)

    Enum.reduce(1..k, grouped, fn i, xs ->
      next = List.replace_at(xs, i, 0)
      attempt(c, next, true)
      next
    end)

    # A prefix of a cached draw cannot cause a new overrun.
    for i <- max(1, k - 8)..(k - 1) do
      prefix = Enum.take(zeros(k - 1), i + 1)
      unless Enum.any?(seen(c), &List.starts_with?(&1, prefix)), do: attempt(c, prefix)
    end

    masked = k - Integer.pow(2, Stream.width(k) - 1)

    for n <- [1, masked, div(k, 2), div(k, 3), div(k, 5), div(k, 7), div(k, 10), k - 2, k - 1],
        n > 0,
        do: attempt(c, zeros(n))

    # Move the distance removed from the count into one surviving slot.
    for i <- 0..min(7, k - 1), n <- bisect(k, div(k, 2)), i <= n do
      cond do
        i == 0 -> attempt(c, zeros(n))
        k - n <= limit -> attempt(c, List.replace_at(zeros(n), i, k - n))
        true -> :ok
      end
    end

    for i <- 1..min(3, k - 1),
        v <- [2, 4, 3, 7, 8, limit],
        v <= limit,
        do: attempt(c, List.replace_at(zeros(k - 1), i, v))
  end

  defp bisect(k, k), do: []
  defp bisect(k, x), do: [x | bisect(k, max(x + 1, div(k + x, 2)))]

  defp replace_all(xs, v, z), do: Enum.map(xs, fn x -> if x == v, do: z, else: x end)

  defp duplicates(c, [k | _] = xs) do
    next =
      Enum.reduce(Enum.uniq(xs), xs, fn v, best ->
        count = Enum.count(tl(best), &(&1 == v))

        if v == k and count > 0 do
          for n <- [div(k, 2), k - 2, k - 1],
              do: attempt(c, replace_all(Enum.take(best, n + 1), k, n))
        end

        if v != 0 and count >= 2 do
          candidate = [k | replace_all(tl(best), v, 0)]
          attempt(c, candidate, true)
          candidate
        else
          best
        end
      end)

    if next == xs, do: next, else: duplicates(c, next)
  end

  defp elements(c, k, values, extra) do
    for i <- 1..k, v <- values, do: attempt(c, List.replace_at(zeros(k), i, v), false, extra)
  end

  defp neighbors(c, k) do
    limit = bound(c, k)
    # A passing [1, 0] leaves the first price intact for every extension.
    unit = k == 1 and Process.get(c.key).best == [1, 1]
    base = if unit, do: 1, else: 0
    prefix = List.duplicate(base, k)
    changed = Enum.take(c.xs, k) != prefix

    for _ <- 1..if(changed, do: 2, else: 1) do
      for n <- Enum.uniq([k + 1, c.hi]),
          n > k and n <= c.hi,
          do: probe(c, [n | prefix], 16)

      elements(c, k, [min(base + 1, limit), limit], 16)

      for _ <- 1..6 do
        for delta <- 1..5 do
          n = k + delta

          if n <= c.hi do
            if delta != 1 and n != c.hi and (n != c.n or changed),
              do: probe(c, [n | prefix])

            if bound(c, n) != limit do
              for _ <- 1..5, do: probe(c, [n], k)
            end
          end

          if k >= 3 and k > delta, do: attempt(c, zeros(k - delta))
        end

        elements(c, k, (base + 1)..min(base + 5, limit)//1, 0)
      end
    end
  end
end
