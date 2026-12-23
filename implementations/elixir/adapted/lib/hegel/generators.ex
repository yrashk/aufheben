# Selected from mvkvc/hegel-elixir 82706da4, MIT. See LICENSE.
defmodule Hegel.Generator do
  @type t(value) :: %__MODULE__{
          draw: (Hegel.TestCase.t() -> value),
          basic: %{schema: map(), parse: (term() -> value)} | nil
        }

  @type t :: t(term())

  defstruct [:draw, :basic, :shape]
  @doc "Draws a value (used by `Hegel.TestCase.draw!/2`)."
  @spec draw!(t(value), Hegel.TestCase.t()) :: value when value: var
  def draw!(%__MODULE__{draw: draw}, tc), do: draw.(tc)

  @doc "Schema form when expressible as one, else `nil`."
  @spec basic(t(value)) :: %{schema: map(), parse: (term() -> value)} | nil
        when value: var
  def basic(%__MODULE__{basic: basic}), do: basic

  @doc """
  Transforms drawn values. When the source has a schema, the schema is
  preserved so parents keep composing.
  """
  @spec map(t(a), (a -> b)) :: t(b) when a: var, b: var
  def map(%__MODULE__{} = gen, fun) do
    case gen.basic do
      nil ->
        %__MODULE__{
          draw: fn tc ->
            with_span!(tc, :mapped, fn -> fun.(gen.draw.(tc)) end)
          end,
          basic: nil
        }

      %{schema: schema, parse: parse} ->
        schema =
          case schema do
            %{type: :integer} ->
              Map.put(schema, :labels, [:mapped | Map.get(schema, :labels, [:integer, :int])])

            _ ->
              schema
          end

        %__MODULE__{
          draw: fn tc -> fun.(parse.(Hegel.TestCase.generate_raw!(tc, schema))) end,
          basic: %{schema: schema, parse: fn raw -> fun.(parse.(raw)) end}
        }
    end
  end

  @doc "Uses a drawn value to choose another generator."
  @spec flat_map(t(a), (a -> t(b))) :: t(b) when a: var, b: var
  def flat_map(%__MODULE__{} = gen, fun) do
    %__MODULE__{
      draw: fn tc ->
        with_span!(tc, :flat_map, fn ->
          intermediate = gen.draw.(tc)
          draw!(fun.(intermediate), tc)
        end)
      end,
      basic: nil
    }
  end

  def with_span!(tc, label, fun), do: Hegel.TestCase.span(tc, label, fun)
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

  alias Hegel.Generator
  import Bitwise

  # `map/2` also reads as "transform a generator" (the StreamData
  # `map(gen, fun)` shape), so name that mistake here instead of failing
  # inside `Hegel.Generator.basic/1` with an opaque FunctionClauseError.
  defp expect_generator!(_name, %Generator{} = generator), do: generator

  defp expect_generator!(name, other) do
    raise ArgumentError,
          "expected a generator for #{name}, got: #{inspect(other)}. " <>
            "map/2 builds a map generator; to transform drawn values use " <>
            "Hegel.Generator.map/2"
  end

  defp validate_opts!(opts, name, allowed) do
    case Keyword.keys(opts) -- allowed do
      [] ->
        :ok

      unknown ->
        raise ArgumentError,
              "unknown option(s) for #{name}: #{inspect(unknown)} " <>
                "(allowed: #{inspect(allowed)})"
    end
  end

  defp basic(schema, parse \\ nil) do
    %Generator{
      draw: fn tc ->
        raw = Hegel.TestCase.generate_raw!(tc, schema)
        if parse, do: parse.(raw), else: raw
      end,
      basic: %{schema: schema, parse: parse || fn raw -> raw end}
    }
  end

  @doc """
  Integers as Elixir integers, defaulting to the 64-bit range.

  Bounds outside int64 use the arbitrary-precision engine path; Elixir
  integers are bignums so no downcasting is ever needed.
  """
  @spec integer(keyword()) :: Generator.t(integer())
  def integer(opts \\ []) do
    validate_opts!(opts, "integer/1", [:min_value, :max_value])
    min = Keyword.get(opts, :min_value, -(1 <<< 63))
    max = Keyword.get(opts, :max_value, (1 <<< 63) - 1)

    unless is_integer(min) and is_integer(max) do
      raise ArgumentError,
            "integer/1 bounds must be integers, got: min_value #{inspect(min)}, " <>
              "max_value #{inspect(max)}"
    end

    if min > max,
      do: raise(ArgumentError, "min_value must not exceed max_value, got: #{min} > #{max}")

    basic(%{type: :integer, min_value: min, max_value: max})
  end

  @doc "Booleans."
  @spec boolean() :: Generator.t(boolean())
  def boolean, do: basic(%{type: :boolean})

  def boolean(p) when is_number(p) and p >= 0 and p <= 1, do: basic(%{type: :boolean, p: p * 1.0})
  def boolean(_), do: raise(ArgumentError, "invalid probability")

  @doc "Always generates `value`."
  @spec constant(term()) :: Generator.t(term())
  def constant(value) do
    %Generator{
      draw: fn tc -> Hegel.TestCase.generate_raw!(tc, %{type: :constant, value: value}) end,
      basic: %{schema: %{type: :constant, value: value}, parse: fn _ -> value end}
    }
  end

  @doc "Alias for `constant/1` (StreamData naming)."
  @spec just(term()) :: Generator.t(term())
  def just(value), do: constant(value)

  @doc "Picks from a fixed non-empty list of values."
  @spec sampled_from(nonempty_list(a)) :: Generator.t(a) when a: var
  def sampled_from([]), do: raise(ArgumentError, "sampled_from requires at least one element")

  def sampled_from(elements) when is_list(elements) do
    schema = %{
      type: :integer,
      labels: [:sample, :int],
      min_value: 0,
      max_value: length(elements) - 1
    }

    %Generator{
      draw: fn tc ->
        Enum.at(elements, Hegel.TestCase.generate_raw!(tc, schema))
      end,
      basic: %{schema: schema, parse: fn raw -> Enum.at(elements, raw) end}
    }
  end

  @doc "Chooses from multiple generators."
  @spec one_of(Generator.t(a), Generator.t(a)) :: Generator.t(a) when a: var
  def one_of(a, b), do: one_of([a, b])

  @spec one_of([Generator.t(a), ...]) :: Generator.t(a) when a: var
  def one_of([]), do: raise(ArgumentError, "one_of requires at least one generator")

  def one_of(sources) when is_list(sources) do
    sources = Enum.map(sources, &expect_generator!(:source, &1))
    basics = Enum.map(sources, &Generator.basic/1)

    if Enum.all?(basics, &(&1 != nil)) do
      schemas = Enum.map(basics, & &1.schema)

      basic(%{type: :one_of, generators: schemas}, fn
        {index, raw} -> Enum.at(basics, index).parse.(raw)
        raw -> raise "expected {index, value}, got #{inspect(raw)}"
      end)
    else
      Hegel.Collections.grouped({:one_of, Enum.map(sources, &Hegel.TestCase.shape/1)}, fn tc ->
        index = Hegel.TestCase.index(tc, length(sources))
        Generator.draw!(Enum.at(sources, index), tc)
      end)
    end
  end

  @doc "Tuples with each position drawn from its generator."
  @spec tuple([Generator.t(term())]) :: Generator.t(tuple())
  def tuple(generators) when is_list(generators) do
    generators = Enum.map(generators, &expect_generator!(:element, &1))
    basics = Enum.map(generators, &Generator.basic/1)

    if Enum.all?(basics, &(&1 != nil)) do
      schemas = Enum.map(basics, & &1.schema)

      basic(%{type: :tuple, elements: schemas}, fn raw when is_list(raw) ->
        raw
        |> Enum.zip(basics)
        |> Enum.map(&parse_position!/1)
        |> List.to_tuple()
      end)
    else
      Hegel.Collections.grouped({:tuple, Enum.map(generators, &Hegel.TestCase.shape/1)}, fn tc ->
        generators |> Enum.map(&Generator.draw!(&1, tc)) |> List.to_tuple()
      end)
    end
  end

  @doc "Builds a generator from an imperative function drawing inside it."
  @spec composite((Hegel.TestCase.t() -> a)) :: Generator.t(a) when a: var
  def composite(fun) when is_function(fun, 1) do
    %Generator{draw: fun, basic: nil}
  end

  defp parse_position!({value, basic}), do: basic.parse.(value)

  # Bounded lists draw each element through the adapted generator.
  def list(elements, opts) do
    opts = Keyword.validate!(opts, [:min_size, :max_size, :group_elements])
    low = Keyword.get(opts, :min_size, 0)
    high = opts[:max_size]

    unless is_integer(low) and is_integer(high) and low >= 0 and low <= high,
      do: raise(ArgumentError, "requires bounded nonnegative sizes")

    Hegel.Collections.grouped({:list, Hegel.TestCase.shape(elements)}, fn tc ->
      Hegel.TestCase.draw_list(tc, elements, low, high, Keyword.get(opts, :group_elements, true))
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
