defmodule Portable do
  alias Hegel.{Generators, Generator, TestCase, Collections}
  defp decode(["integer", s]) when is_binary(s), do: String.to_integer(s)
  defp decode(xs) when is_list(xs), do: Enum.map(xs, &decode/1)
  defp decode(m) when is_map(m), do: Map.new(m, fn {k, x} -> {k, decode(x)} end)
  defp decode(x), do: x

  defp encode(x) when is_integer(x) and abs(x) >= 9_223_372_036_854_775_808,
    do: ["integer", Integer.to_string(x)]

  defp encode(%{type: "bytes", value: x} = node), do: %{node | value: ["bytes", Base.encode64(x)]}
  defp encode({:ieee, n}), do: ["float", encode(n)]
  defp encode(x) when x === -0.0, do: ["float", encode(9_223_372_036_854_775_808)]
  defp encode(t) when is_tuple(t), do: encode(Tuple.to_list(t))
  defp encode(xs) when is_list(xs), do: Enum.map(xs, &encode/1)
  defp encode(m) when is_map(m), do: Map.new(m, fn {k, x} -> {k, encode(x)} end)
  defp encode(x), do: x

  defp ip_text(ip) when tuple_size(ip) == 4, do: List.to_string(:inet.ntoa(ip))

  defp ip_text(ip) do
    bytes = for part <- Tuple.to_list(ip), into: <<>>, do: <<part::16>>
    Base.encode16(bytes, case: :lower)
  end

  defp generator(%{"kind" => "float"} = p) do
    g =
      Generators.float(
        ieee: true,
        width: p["width"],
        min_value: p["lo"],
        max_value: p["hi"],
        exclude_min: Map.get(p, "lo_open", false),
        exclude_max: Map.get(p, "hi_open", false)
      )

    Generator.map(g, fn x ->
      ["f64", Base.encode16(<<Hegel.Floats.bits(x)::64>>, case: :lower)]
    end)
  end

  defp generator(%{"kind" => "binary", "minimum" => lo, "maximum" => hi}) do
    Generator.map(Generators.binary(min_size: lo, max_size: hi), &["bytes", Base.encode64(&1)])
  end

  defp generator(%{"kind" => "text"} = p),
    do: Generators.text(min_size: p["minimum"], max_size: p["maximum"], alphabet: p["alphabet"])

  defp generator(%{"kind" => "characters"} = p),
    do:
      Generators.characters(
        codec: p["codec"],
        min_codepoint: p["min_codepoint"],
        max_codepoint: p["max_codepoint"],
        include_characters: p["include_characters"],
        exclude_characters: p["exclude_characters"]
      )

  defp generator(%{"kind" => "ipv4", "base" => base, "prefix" => prefix}) do
    <<a, b, c, d>> = <<base::32>>
    Generator.map(Generators.ipv4({a, b, c, d}, prefix), &ip_text/1)
  end

  defp generator(%{"kind" => "ipv4"}), do: Generator.map(Generators.ipv4(), &ip_text/1)

  defp generator(%{"kind" => "ipv6", "mixed" => mixed}),
    do: Generator.map(if(mixed, do: Generators.ip(), else: Generators.ipv6()), &ip_text/1)

  defp generator(%{"kind" => "uuid", "version" => v, "allow_nil" => allow}) do
    g = Generators.uuid(version: if(v != 0, do: v), allow_nil: allow)
    Generator.map(g, &Base.encode16(&1, case: :lower))
  end

  defp generator(%{"kind" => "boolean"}), do: Generators.boolean()
  defp generator(%{"kind" => "weighted", "p" => p}), do: Generators.boolean(p)

  defp generator(%{"kind" => k, "lo" => lo, "hi" => hi}) when k in ["integer", "dependent"],
    do: Generators.integer(min_value: lo, max_value: hi)

  defp generator(%{"kind" => "affine"} = p),
    do: Generator.map(generator(%{p | "kind" => "integer"}), &(&1 * p["scale"] + p["offset"]))

  defp generator(%{"kind" => "sample", "values" => values}), do: Generators.sampled_from(values)
  defp generator(%{"kind" => "constant", "value" => value}), do: Generators.constant(value)

  defp generator(%{"kind" => "tree"} = p),
    do:
      Generators.tree(generator(%{p | "kind" => "integer"}),
        max_depth: p["depth"],
        max_leaves: p["leaves"]
      )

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
    parts |> Enum.map(&generator/1) |> Generators.tuple()
  end

  defp generator(%{"kind" => "branch", "parts" => parts}),
    do: Generators.one_of(Enum.map(parts, &generator/1))

  defp generator(%{"kind" => kind} = p) when kind in ["unique", "set"] do
    g = Collections.unique(generator(%{p | "kind" => "integer"}), p["minimum"], p["maximum"])
    if kind == "set", do: Generator.map(g, fn xs -> ["set", Enum.sort(xs)] end), else: g
  end

  defp generator(%{"kind" => "filter"} = p),
    do: Collections.filter(generator(%{p | "kind" => "integer"}), &(rem(&1, p["divisor"]) != 0))

  defp generator(%{"kind" => "flatmap"} = p) do
    Generator.flat_map(generator(%{p | "kind" => "integer"}), fn n ->
      Generators.list(Generators.boolean(), min_size: n, max_size: n)
      |> Generator.map(&[n, &1])
    end)
  end

  defp generator(%{"kind" => "permutation", "values" => xs}),
    do: Collections.select(xs, length(xs), length(xs))

  defp generator(%{"kind" => "subsequence"} = p),
    do: Collections.select(p["values"], p["minimum"], p["maximum"], ordered: true)

  defp generator(%{"kind" => "dict"} = p),
    do: Collections.select(p["values"], p["minimum"], p["maximum"], values: Generators.boolean())

  defp stream_steps(tc, p) do
    {_, sum} =
      Enum.reduce(p["steps"], {[tc], 0}, fn [op, id | bounds], {streams, total} ->
        owner = Enum.fetch!(streams, id)

        case op do
          "clone" ->
            {streams ++ [TestCase.clone(owner)], total}

          "int" ->
            [lo, hi] = if bounds == [], do: [p["lo"], p["hi"]], else: bounds
            x = TestCase.draw!(owner, Generators.integer(min_value: lo, max_value: hi))
            {streams, total + x}

          "boolean" ->
            x = TestCase.draw!(owner, Generators.boolean())
            {streams, if(x, do: total + 1, else: total)}
        end
      end)

    sum
  end

  def run(req) do
    p = decode(req["program"])

    replay =
      case req["op"] do
        nil -> false
        "run" -> false
        "replay" -> true
      end

    if replay and p["kind"] in ["list", "counted", "counted-sum", "integer", "affine"] and
         is_nil(p["fail_at"]),
       do: raise(ArgumentError, "missing failure threshold")

    if not replay and p["kind"] == "counted-sum" do
      budget = req["budget"]
      valid = if p["shrink"] == true,
        do: budget in 1..33 and (budget > 1 or p["hi"] <= 10),
        else: budget in 1..24
      unless valid, do: raise(ArgumentError, "unsupported counted sum budget")
    end

    unless supported?(p) or
             (replay and
                (p["kind"] in ["list", "streams"] or
                   (p["kind"] in ["counted", "counted-sum"] and p["lo"] == 0))),
           do: raise(ArgumentError, "unsupported program")

    g = if p["kind"] not in ["counted", "counted-sum", "streams"], do: generator(p)

    body = fn tc ->
      x =
        case p["kind"] do
          "streams" ->
            stream_steps(tc, p)

          kind when kind in ["counted", "counted-sum"] ->
            readings = TestCase.draw_counted!(tc, p["hi"], sized: Map.get(p, "sized", false))
            if kind == "counted-sum", do: Enum.sum(readings), else: length(readings)

          "list" ->
            Enum.sum(TestCase.draw!(tc, g))

          _ ->
            TestCase.draw!(tc, g)
        end

      if p["kind"] == "dependent" do
        y = TestCase.draw!(tc, g)

        TestCase.draw!(
          tc,
          Generators.composite(fn t ->
            TestCase.generate_raw!(t, %{
              type: :integer,
              min_value: min(x, y),
              max_value: max(x, y),
              dependent: true
            })
          end)
        )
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
        shrink: p["kind"] not in ["streams", "counted-sum"] or p["shrink"] == true,
        suppress_health_checks: if(p["suppress_filter"], do: [:filter_too_much], else: []),
        observe: fn e -> Process.put(ref, [e | Process.get(ref)]) end
      ]

      result =
        try do
          if replay do
            Hegel.replay_once!(body, req["blob"], opts)

            case Process.get(ref) do
              [%{verdict: "pass", choice_nodes: nodes}] ->
                %{blob: Hegel.Tape.encode(Enum.map(nodes, &Hegel.Tape.value/1))}

              _ ->
                raise ArgumentError, "replay rejected by assumption"
            end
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
      if not replay and p["kind"] == "counted-sum" and p["shrink"] and p["fail_at"] == 1 do
        first = Enum.find(history, &(&1.phase == "generate" and &1.verdict == "fail"))
        unless match?(%{draws: [_, x | _]} when x > 0, first),
          do: raise(ArgumentError, "expected a positive first reading")
      end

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

  defp supported?(%{"kind" => "streams", "shrink" => true, "steps" => steps} = p) do
    {clones, draws} = Enum.split_while(steps, &(hd(&1) == "clone"))
    depth = length(clones)

    chain =
      depth > 0 and Enum.with_index(clones) |> Enum.all?(fn {step, i} -> step == ["clone", i] end)

    case draws do
      [["int", ^depth | _]] ->
        chain

      [["int", ^depth | x], ["int", ^depth | y]] ->
        bounds = [p["lo"], p["hi"]]
        a = if x == [], do: bounds, else: x
        b = if y == [], do: bounds, else: y
        chain and (a == b or (hd(a) == 0 and hd(b) == 0))

      [["int", a | _], ["int", b | _]] ->
        clones == [["clone", 0], ["clone", 0]] and Enum.sort([a, b]) == [1, 2]

      _ ->
        false
    end
  end

  defp supported?(%{"kind" => "streams"}), do: true

  defp supported?(%{"kind" => "counted-sum", "lo" => 0, "hi" => hi, "fail_at" => 1, "shrink" => true} = p),
    do: hi in 1..10 and Map.get(p, "fail_through", 1) >= 1 and Map.get(p, "multiple_of", 1) == 1

  defp supported?(%{"kind" => "counted-sum", "lo" => 0, "hi" => hi, "fail_at" => 0, "shrink" => true} = p),
    do: hi in 0..65 and Map.get(p, "fail_through", 0) >= 0

  defp supported?(%{"kind" => "counted-sum", "lo" => 0, "hi" => hi, "fail_at" => start, "shrink" => false}),
    do: hi in 1..10 and is_integer(start)

  defp supported?(%{"kind" => "counted", "lo" => 0, "hi" => hi} = p),
    do: hi >= 0 and (hi <= 10 or p["fail_at"] in [nil, 0])

  defp supported?(%{"kind" => "list", "minimum" => 2, "maximum" => 2, "lo" => 0}), do: true

  defp supported?(%{"kind" => "list", "minimum" => a, "maximum" => b, "lo" => 0})
       when a < b, do: true

  defp supported?(%{"kind" => "list"} = p), do: not Map.has_key?(p, "fail_at")

  defp supported?(%{"kind" => "sequence", "element" => element} = p),
    do: not Map.has_key?(p, "fail_at") and supported?(element)

  defp supported?(%{"kind" => kind, "parts" => parts}) when kind in ["branch", "tuple"],
    do: Enum.all?(parts, &supported?/1)

  defp supported?(p),
    do:
      p["kind"] in [
        "integer",
        "tree",
        "dependent",
        "affine",
        "boolean",
        "weighted",
        "ipv4",
        "float",
        "binary",
        "text",
        "characters",
        "ipv6",
        "uuid",
        "constant",
        "sample",
        "filter",
        "flatmap",
        "unique",
        "set",
        "permutation",
        "subsequence",
        "dict"
      ]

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
