defmodule Portable do
  alias Hegel.{Generators, Generator, TestCase}
  defp decode(["integer", s]) when is_binary(s), do: String.to_integer(s)
  defp decode(xs) when is_list(xs), do: Enum.map(xs, &decode/1)
  defp decode(m) when is_map(m), do: Map.new(m, fn {k, x} -> {k, decode(x)} end)
  defp decode(x), do: x

  defp encode(x) when is_integer(x) and abs(x) >= 9_223_372_036_854_775_808,
    do: ["integer", Integer.to_string(x)]

  defp encode(xs) when is_list(xs), do: Enum.map(xs, &encode/1)
  defp encode(m) when is_map(m), do: Map.new(m, fn {k, x} -> {k, encode(x)} end)
  defp encode(x), do: x

  defp generator(%{"kind" => "boolean"}), do: Generators.boolean()
  defp generator(%{"kind" => "weighted", "p" => p}), do: Generators.boolean(p)

  defp generator(%{"kind" => k, "lo" => lo, "hi" => hi}) when k in ["integer", "dependent"],
    do: Generators.integer(min_value: lo, max_value: hi)

  defp generator(%{"kind" => "affine"} = p),
    do: Generator.map(generator(%{p | "kind" => "integer"}), &(&1 * p["scale"] + p["offset"]))

  defp generator(%{"kind" => "sample", "values" => values}), do: Generators.sampled_from(values)
  defp generator(%{"kind" => "constant", "value" => value}), do: Generators.constant(value)

  defp generator(%{"kind" => "list"} = p),
    do:
      generator(%{p | "kind" => "integer"})
      |> Generators.list(
        min_size: p["minimum"],
        max_size: p["maximum"],
        group_elements: p["group_elements"] != false
      )

  defp generator(%{"kind" => "sequence"} = p),
    do: Generators.list(generator(p["element"]), min_size: p["minimum"], max_size: p["maximum"])

  defp generator(%{"kind" => "tuple", "parts" => parts}) do
    parts |> Enum.map(&generator/1) |> Generators.tuple() |> Generator.map(&Tuple.to_list/1)
  end

  def run(req) do
    p = decode(req["program"])

    replay =
      case req["op"] do
        nil -> false
        "run" -> false
        "replay" -> true
      end

    unless supported?(p) or (replay and p["kind"] == "list"),
      do: raise(ArgumentError, "unsupported program")

    g = generator(p)

    body = fn tc ->
      draw = TestCase.draw!(tc, g)
      x = if p["kind"] == "list", do: Enum.sum(draw), else: draw

      if p["kind"] == "dependent" do
        y = TestCase.draw!(tc, g)
        TestCase.draw!(tc, Generators.integer(min_value: min(x, y), max_value: max(x, y)))
      end

      if p["even_only"], do: TestCase.assume(tc, rem(x, 2) == 0)
      if k = p["multiple_of"], do: TestCase.assume(tc, rem(x, k) == 0)

      fail =
        if threshold = p["fail_at"],
          do: threshold <= x and x <= Map.get(p, "fail_through", x),
          else: replay

      if fail, do: raise("counterexample")
    end

    ref = make_ref()
    Process.put(ref, [])

    try do
      opts = [
        test_cases: req["budget"] || 32,
        print_blob: false,
        suppress_health_checks: if(p["suppress_filter"], do: [:filter_too_much], else: []),
        observe: fn e -> Process.put(ref, [e | Process.get(ref)]) end
      ]

      result =
        try do
          if replay do
            Hegel.replay_once!(body, req["blob"], opts)
            [%{verdict: "pass", choice_nodes: nodes}] = Process.get(ref)
            %{blob: Hegel.Tape.encode(Enum.map(nodes, & &1.value))}
          else
            Hegel.test!(body, Keyword.put(opts, :seed, decode(req["seed"])))
            %{status: "pass"}
          end
        rescue
          e in Hegel.Failure ->
            unless String.starts_with?(e.message, "counterexample\n"),
              do: reraise(e, __STACKTRACE__)

            %{status: "fail", draws: hd(Process.get(ref)).draws, blob: e.blob}

          e in Hegel.EngineError ->
            case e.code do
              :filter -> %{status: "health_check", check: "filter_too_much"}
              :unsatisfiable -> %{status: "unsatisfiable"}
              _ -> reraise(e, __STACKTRACE__)
            end
        end

      history = Process.get(ref)

      encode(
        if replay,
          do: %{event: hd(history), blob: result.blob},
          else: %{trace: Enum.reverse(history), result: result}
      )
    after
      Process.delete(ref)
    end
  end

  defp check(expected, actual, context) do
    actual = JSON.decode!(JSON.encode!(actual))

    if actual !== expected do
      pair =
        Enum.zip(expected["trace"] || [], actual["trace"] || [])
        |> Enum.find(fn {a, b} -> a !== b end)

      raise inspect({context, pair, expected["result"], actual["result"]}, limit: 50)
    end
  end

  defp supported?(%{"kind" => "list", "minimum" => 2, "maximum" => 2, "lo" => 0}), do: true

  defp supported?(%{"kind" => "list", "minimum" => a, "maximum" => b, "lo" => 0})
       when a <= 2 and a < b, do: true

  defp supported?(%{"kind" => "list"} = p), do: not Map.has_key?(p, "fail_at")

  defp supported?(%{"kind" => "sequence", "element" => element}),
    do: element["kind"] in ["integer", "boolean", "sample"]

  defp supported?(%{"kind" => "tuple", "parts" => parts}), do: Enum.all?(parts, &supported?/1)

  defp supported?(p),
    do:
      p["kind"] in ["integer", "dependent", "affine", "boolean", "weighted", "constant", "sample"]

  def verify(path) do
    totals =
      for file <- Path.wildcard(Path.join(path, "**/*.json")),
          doc = JSON.decode!(File.read!(file)),
          row <- doc["runs"],
          reduce: {0, 0, 0, 0} do
        {n, c, b, s} ->
          p = row["program"]

          if supported?(p) do
            ctx = {file, p, row["seed"]}
            req = Map.put_new(row, "budget", doc["settings"]["test_cases"])
            check(Map.take(row, ["trace", "result"]), run(req), ctx)
            blob = row["result"]["blob"]

            if blob do
              check(
                %{"event" => List.last(row["trace"]), "blob" => blob},
                run(%{"program" => p, "op" => "replay", "blob" => blob}),
                ctx
              )
            end

            {n + 1, c + length(row["trace"]), b + if(blob, do: 1, else: 0), s}
          else
            {n, c, b, s + 1}
          end
      end

    {n, c, b, s} = totals
    if n == 0, do: raise("empty corpus")
    IO.puts("#{n} runs, #{c} callbacks, #{b} replays, #{s} skipped")
  end
end

case System.argv() do
  [path] ->
    Portable.verify(path)

  [] ->
    for line <- IO.stream(:stdio, :line) do
      try do
        IO.puts(JSON.encode!(Portable.run(JSON.decode!(line))))
      rescue
        e -> IO.puts(JSON.encode!(%{error: Exception.message(e)}))
      end
    end
end
