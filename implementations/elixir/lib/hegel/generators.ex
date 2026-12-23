defmodule Hegel.Generator do
  defstruct [:draw, :basic, :shape]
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
  @doc "A finite float. Set :ieee to true for tagged non-finite values or :width to 32 for binary32."
  def float(opts \\ []), do: Hegel.Floats.generator(opts)

  @doc "Arbitrary bytes with inclusive :min_size and :max_size."
  def binary(opts \\ []), do: Hegel.Sized.binary(opts)
  @doc "UTF-8 text with optional :alphabet and size bounds in codepoints."
  def text(opts \\ []), do: Hegel.Sized.text(opts)
  @doc "One scalar with codec, codepoint limits, inclusions and exclusions."
  def characters(opts \\ []), do: Hegel.Sized.characters(opts)

  @doc """
  Draw a leaf or a pair of trees. The depth counts nested pairs.
  Options are `:max_depth` (default 32) and `:max_leaves` (default 100).
  """
  def tree(%Hegel.Generator{} = leaf, opts \\ []), do: Hegel.Tree.generator(leaf, opts)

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
    do:
      Hegel.Collections.grouped({:tuple, Enum.map(gs, &TestCase.shape/1)}, fn tc ->
        Enum.map(gs, &Generator.draw!(&1, tc)) |> List.to_tuple()
      end)

  def one_of([]), do: raise(ArgumentError, "empty choice")

  def one_of(gs) do
    Hegel.Collections.grouped({:one_of, Enum.map(gs, &TestCase.shape/1)}, fn tc ->
      Generator.draw!(Enum.fetch!(gs, TestCase.index(tc, length(gs))), tc)
    end)
  end

  def list(g, opts) do
    opts = Keyword.validate!(opts, [:min_size, :max_size, :group_elements])
    low = Keyword.get(opts, :min_size, 0)
    high = opts[:max_size]

    unless is_integer(low) and is_integer(high) and low >= 0 and low <= high,
      do: raise(ArgumentError, "requires bounded nonnegative sizes")

    Hegel.Collections.grouped({:list, TestCase.shape(g)}, fn tc ->
      Hegel.TestCase.draw_list(tc, g, low, high, Keyword.get(opts, :group_elements, true))
    end)
  end

  @doc "Generate an IPv4 tuple."
  defdelegate ipv4(), to: Hegel.Addresses
  @doc "Generate an IPv4 tuple in a canonical network, including its endpoints."
  defdelegate ipv4(base, prefix), to: Hegel.Addresses
  @doc "Generate an IPv6 tuple."
  defdelegate ipv6(), to: Hegel.Addresses
  @doc "Generate an IPv4 or IPv6 tuple."
  defdelegate ip(), to: Hegel.Addresses
  @doc "Generate 16 UUID bytes with optional :version (1..5) or :allow_nil."
  def uuid(opts \\ []), do: Hegel.Addresses.uuid(opts)
end
