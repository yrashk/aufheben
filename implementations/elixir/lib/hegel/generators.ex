defmodule Hegel.Generator do
  defstruct [:draw, :basic]
  def basic(g), do: g.basic
  def draw!(g, tc), do: g.draw.(tc)

  def map(%{basic: %{schema: %{type: :integer} = schema, parse: parse}}, f) do
    schema = Map.put(schema, :labels, [:mapped | Map.get(schema, :labels, [:integer, :int])])
    transform = fn x -> f.(parse.(x)) end

    %__MODULE__{
      basic: %{schema: schema, parse: transform},
      draw: fn tc -> transform.(Hegel.TestCase.generate_raw!(tc, schema)) end
    }
  end

  def map(g, f) do
    basic = if g.basic, do: %{g.basic | parse: fn x -> f.(g.basic.parse.(x)) end}
    %__MODULE__{draw: fn tc -> f.(draw!(g, tc)) end, basic: basic}
  end

  def flat_map(g, f), do: %__MODULE__{draw: fn tc -> g |> draw!(tc) |> f.() |> draw!(tc) end}
end

defmodule Hegel.Generators do
  alias Hegel.{Generator, TestCase}

  defp basic(schema) do
    %Generator{
      basic: %{schema: schema, parse: &Function.identity/1},
      draw: &TestCase.generate_raw!(&1, schema)
    }
  end

  def integer(opts \\ []) do
    opts =
      Keyword.validate!(opts,
        min_value: -9_223_372_036_854_775_808,
        max_value: 9_223_372_036_854_775_807
      )

    lo = opts[:min_value]
    hi = opts[:max_value]

    unless is_integer(lo) and is_integer(hi),
      do: raise(ArgumentError, "integer/1 bounds must be integers")

    if lo > hi, do: raise(ArgumentError, "invalid interval, got: #{lo} > #{hi}")
    basic(%{type: :integer, min_value: lo, max_value: hi})
  end

  def boolean, do: boolean(0.5)
  def boolean(p) when is_number(p) and p >= 0 and p <= 1, do: basic(%{type: :boolean, p: p * 1.0})
  def boolean(_), do: raise(ArgumentError, "invalid probability")
  def composite(f) when is_function(f, 1), do: %Generator{draw: f}
  def constant(value), do: basic(%{type: :constant, value: value})
  def just(value), do: constant(value)

  def sampled_from([]), do: raise(ArgumentError, "empty sample")

  def sampled_from(values) when is_list(values) do
    schema = %{
      type: :integer,
      labels: [:sample, :int],
      min_value: 0,
      max_value: length(values) - 1
    }

    parse = &Enum.fetch!(values, &1)

    %Generator{
      basic: %{schema: schema, parse: parse},
      draw: fn tc -> parse.(TestCase.generate_raw!(tc, schema)) end
    }
  end

  def tuple(gs),
    do: composite(fn tc -> Enum.map(gs, &Generator.draw!(&1, tc)) |> List.to_tuple() end)

  def list(g, opts) do
    opts = Keyword.validate!(opts, [:min_size, :max_size])
    n = opts[:min_size]

    unless is_integer(n) and n >= 0 and n == opts[:max_size],
      do: raise(ArgumentError, "requires fixed size")

    composite(fn tc -> for _ <- 1..n//1, do: Generator.draw!(g, tc) end)
  end
end
