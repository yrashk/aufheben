defmodule Hegel.EngineError do
  defexception [:code, :message]
end

defmodule Hegel.Failure do
  defexception [:message, :origins, :seed, :blob, :caveat]
end

defmodule Hegel do
  alias Hegel.{Stream, TestCase, Tape, Shrink, EngineError}

  def test!(fun, opts \\ []) do
    unless is_function(fun, 1), do: raise(ArgumentError, "test! expects a 1-arity function")
    seed = opts[:seed] || :rand.uniform(18_446_744_073_709_551_616) - 1
    budget = Keyword.get(opts, :test_cases, 100)
    unless is_integer(budget) and budget > 0, do: raise(ArgumentError, "invalid test_cases")

    unless is_integer(seed) and seed in 0..18_446_744_073_709_551_615,
      do: raise(ArgumentError, "invalid seed")

    config = %{fun: fun, opts: opts, run: make_ref(), budget: budget, seed: seed}
    generate(config, Stream.root(seed), 0, 0, MapSet.new(), nil)
  end

  def replay_blob!(fun, blob, opts \\ []) do
    replay(fun, blob, opts, true)
  end

  @doc false
  def replay_once!(fun, blob, opts), do: replay(fun, blob, opts, false)

  defp replay(fun, blob, opts, confirm?) do
    if opts[:seed] != nil, do: raise(ArgumentError, "invalid :seed option for a replay")

    tape =
      try do
        Tape.decode(blob)
      rescue
        _ -> raise EngineError, code: :invalid, message: "invalid failure blob"
      end

    config = %{fun: fun, opts: opts, run: make_ref(), seed: nil}
    phase = if confirm?, do: "unreported", else: "final"
    r = invoke(config, phase, nil, tape, false)

    case r.verdict do
      "fail" when confirm? -> report(config, confirm(config, "final", r.values))
      "fail" -> report(config, r)
      "interrupted" -> raise EngineError, code: :invalid, message: "incompatible failure blob"
      _ -> :ok
    end
  end

  defp propose(root, seen, {nodes, groups, n}) when n > 0 and groups != [] do
    {candidate, root} = Stream.copy_pair(root, nodes, groups)
    more = {nodes, groups, n - 1}

    if is_nil(candidate) or MapSet.member?(seen, candidate),
      do: propose(root, seen, more),
      else: {candidate, root, more}
  end

  defp propose(root, _, _), do: {nil, root, nil}

  defp generate(%{budget: n}, _, n, _, _, _), do: :ok

  defp generate(config, root, valid, invalid, seen, pending) do
    {prefix, root, more} = propose(root, seen, pending)
    first = valid + invalid == 0 and config.budget > 1
    ref = make_ref()
    {rng, root} = if first, do: {nil, root}, else: Stream.child(root, ref)
    r = invoke(config, "generate", rng, prefix, false, ref)

    case r.verdict do
      "pass" when r.nodes == [] ->
        :ok

      "pass" ->
        pending = if valid >= 9 and is_nil(prefix), do: {r.nodes, r.groups, 5}, else: more
        generate(config, root, valid + 1, invalid, MapSet.put(seen, r.values), pending)

      verdict when verdict in ["reject", "interrupted"] ->
        cond do
          valid < 10 and invalid + 1 >= 50 and
              :filter_too_much not in Keyword.get(config.opts, :suppress_health_checks, []) ->
            raise EngineError, code: :filter, message: "FilterTooMuch"

          invalid + 1 > 458 + 100 * valid ->
            if valid == 0,
              do: raise(EngineError, code: :unsatisfiable, message: "Unsatisfiable"),
              else: :ok

          true ->
            generate(config, root, valid, invalid + 1, MapSet.put(seen, r.values), more)
        end

      "fail" ->
        finish(config, r, root)

      _ ->
        raise EngineError, code: :invalid, message: "unexpected interruption"
    end
  end

  defp invoke(config, phase, rng, tape, eligible, ref \\ make_ref(), limit \\ nil) do
    tc = %TestCase{ref: ref, run_ref: config.run, is_last_run: phase == "final"}

    Process.put(ref, %{
      root: ref,
      replay: phase in ["unreported", "final"],
      depth: 0,
      child_spans: [],
      nodes: [],
      spans: [],
      position: 0,
      limit: limit,
      collection: nil,
      draws: [],
      notes: [],
      rng: rng,
      tape: tape
    })

    {verdict, error, stack} =
      try do
        config.fun.(tc)
        {"pass", nil, []}
      rescue
        e in EngineError -> reraise(e, __STACKTRACE__)
        e -> {"fail", e, __STACKTRACE__}
      catch
        {:hegel, :assume} ->
          {"reject", nil, []}

        {:hegel, :stop_test} ->
          {"interrupted", nil, []}

        kind, value ->
          reason = if kind == :throw, do: :thrown, else: kind
          {"fail", RuntimeError.exception(inspect({reason, value})), __STACKTRACE__}
      end

    s = Process.get(ref)
    nodes = TestCase.materialize(s.nodes)
    draws = Enum.reverse(s.draws)

    if observe = config.opts[:observe] do
      event = %{
        phase: phase,
        draws: Enum.map(draws, &elem(&1, 1)),
        verdict: verdict,
        choice_nodes: if(phase == "unreported", do: nil, else: nodes)
      }

      observe.(
        if phase == "shrink",
          do: Map.put(event, :accepted, eligible and verdict == "fail"),
          else: event
      )
    end

    %{
      verdict: verdict,
      nodes: nodes,
      groups: TestCase.groups(s.spans),
      collection: s.collection,
      values: Enum.map(nodes, &Hegel.Tape.value/1),
      draws: draws,
      notes: Enum.reverse(s.notes),
      error: error,
      stack: stack
    }
  after
    TestCase.close(ref)
  end

  defp confirm(config, phase, xs) do
    r = invoke(config, phase, nil, xs, false)

    if r.verdict != "fail" or r.values != xs,
      do: raise(EngineError, code: :unstable, message: "unstable failure")

    r
  end

  defp finish(config, initial, root) do
    shrink = Keyword.get(config.opts, :shrink, true)
    confirmations = if shrink, do: 5, else: 4
    for _ <- 1..confirmations, do: confirm(config, "unreported", initial.values)

    best = if shrink, do: reduce(config, initial, root), else: initial.values
    report(config, confirm(config, "final", best))
  end

  defp reduce(config, %{collection: {:counted, hi, sized}, values: [n | xs] = values}, root)
       when length(xs) == n do
    Hegel.Counted.reduce(root, values, hi, sized, fn ref, rng, prefix, limit, eligible ->
      invoke(config, "shrink", rng, prefix, eligible, ref, limit)
    end)
  end

  defp reduce(config, initial, root) do
    case initial.nodes do
      [%{type: "clone"} | _] ->
        Shrink.cloned(initial.nodes, fn tape, eligible ->
          r = invoke(config, "shrink", nil, tape, eligible)
          r.verdict == "fail" and r.values == tape
        end)

      [%{type: "integer", constraints: c, value: x}] ->
        [
          Shrink.integer(c.min_value, c.max_value, x, fn n, eligible ->
            coarse = c.min_value == 0 and x <= 10 and n == 0
            invoke(config, "shrink", nil, [n], eligible and not coarse).verdict == "fail"
          end)
        ]

      [
        %{type: "integer", constraints: %{min_value: 0, max_value: high}},
        %{type: "integer", constraints: %{min_value: 0, max_value: high}}
      ]
      when elem(initial.collection, 0) == 2 and elem(initial.collection, 1) == 2 ->
        Shrink.pair(high, initial.values, fn tape, eligible ->
          r = invoke(config, "shrink", nil, tape, eligible)
          r.verdict == "fail" and r.values == tape
        end)

      [
        %{type: "boolean"},
        %{type: "integer", constraints: %{min_value: 0, max_value: high}} | _
      ] ->
        Hegel.ListShrink.reduce(root, initial.collection, high, initial.nodes, fn tape,
                                                                                  eligible ->
          r = invoke(config, "shrink", nil, tape, eligible)
          r.verdict == "fail" and r.values == tape
        end)

      _ ->
        initial.values
    end
  end

  defp report(config, r) do
    blob = Tape.encode(r.values)

    if Keyword.get(config.opts, :print_blob, true),
      do: IO.puts(:stderr, "reproduction blob: #{blob}")

    seed = if config.seed, do: "\nre-run with seed: #{config.seed}", else: ""

    values =
      Enum.with_index(r.draws, 1)
      |> Enum.map_join("\n", fn {{name, v}, i} -> "#{name || "draw_#{i}"} = #{inspect(v)}" end)

    notes = if r.notes == [], do: "", else: "\nnotes:\n" <> Enum.join(r.notes, "\n")
    message = Exception.message(r.error) <> seed <> "\ndrawn values:\n" <> values <> notes

    raise Hegel.Failure,
      message: message,
      blob: blob,
      origins: Enum.map(Enum.take(r.stack, 1), &Exception.format_stacktrace_entry/1),
      seed: config.seed
  end
end
