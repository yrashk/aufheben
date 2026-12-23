defmodule Baseline do
  alias Hegel.Generators, as: G
  alias Hegel.TestCase, as: TC

  def draws(tc, p) do
    int = fn -> G.integer(min_value: p["lo"], max_value: p["hi"]) end

    case p["kind"] do
      "boolean" ->
        [TC.draw!(tc, G.boolean())]

      "integer" ->
        [TC.draw!(tc, int.())]

      "affine" ->
        gen = Hegel.Generator.map(int.(), &(&1 * p["scale"] + p["offset"]))
        [TC.draw!(tc, gen)]

      "list" ->
        [TC.draw!(tc, G.list(int.(), min_size: p["minimum"], max_size: p["maximum"]))]

      "dependent" ->
        a = TC.draw!(tc, int.())
        b = TC.draw!(tc, int.())
        [a, b, TC.draw!(tc, G.integer(min_value: min(a, b), max_value: max(a, b)))]
    end
  end

  def body(tc, p) do
    previous = Process.get(:trace)
    Process.put(:trace, [%{draws: [], verdict: "interrupted"} | previous])
    values = draws(tc, p)
    x = if is_list(hd(values)), do: Enum.sum(hd(values)), else: hd(values)

    verdict =
      cond do
        p["even_only"] && rem(x, 2) != 0 -> "reject"
        p["multiple_of"] && rem(x, p["multiple_of"]) != 0 -> "reject"
        p["fail_at"] && x >= p["fail_at"] && x <= Map.get(p, "fail_through", x) -> "fail"
        true -> "pass"
      end

    Process.put(:trace, [%{draws: values, verdict: verdict} | previous])

    case verdict do
      "reject" -> TC.assume(tc, false)
      "fail" -> raise "baseline counterexample"
      "pass" -> :ok
    end
  end

  def run(request) do
    p = request["program"]
    property = &body(&1, p)
    Process.put(:trace, [])

    opts = [
      database: false,
      print_blob: false,
      derandomize: false,
      phases: [:generate, :shrink],
      report_multiple_failures: false,
      test_cases: request["budget"],
      verbosity: :quiet,
      suppress_health_checks: if(p["suppress_filter"], do: [:filter_too_much], else: [])
    ]

    status =
      try do
        if request["blob"] do
          Hegel.replay_blob!(property, request["blob"], opts)
        else
          Hegel.test!(property, Keyword.put(opts, :seed, request["seed"]))
        end

        "pass"
      rescue
        e in Hegel.Failure ->
          if String.contains?(e.message, "baseline counterexample"),
            do: "fail",
            else: reraise(e, __STACKTRACE__)

        e in Hegel.EngineError ->
          cond do
            String.contains?(e.message, "FilterTooMuch") -> "health_check"
            String.contains?(e.message, "Unsatisfiable") -> "unsatisfiable"
            true -> reraise e, __STACKTRACE__
          end
      end

    %{trace: Enum.reverse(Process.get(:trace)), status: status}
  rescue
    e -> %{error: Exception.message(e)}
  end
end

{:ok, core} = Hegel.Native.engine_version()
IO.puts(JSON.encode!(%{runtime: System.version(), core: core}))

for line <- IO.stream(:stdio, :line) do
  # The default JSON decoder limits integers to 310 decimal digits.
  {input, nil, ""} = JSON.decode(line, nil, integer: &String.to_integer/1)
  IO.puts(JSON.encode!(Baseline.run(input)))
end
