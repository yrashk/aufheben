defmodule Hegel.Collections do
  @moduledoc "Native retry and position generators shared by the Elixir frontends."
  alias Hegel.{Generator, TestCase}

  @doc false
  def grouped(label, fun) do
    %Generator{shape: label, draw: fn tc -> TestCase.span(tc, label, fn -> fun.(tc) end) end}
  end

  @doc "Try up to three draws and interrupt this case if none satisfies the predicate."
  def filter(g, predicate) do
    grouped({:filter, TestCase.shape(g)}, fn tc ->
      Enum.reduce_while(1..3, nil, fn i, _ ->
        x = TestCase.span(tc, :attempt, fn -> Generator.draw!(g, tc) end)

        cond do
          predicate.(x) -> {:halt, x}
          i == 3 -> throw({:hegel, :stop_test})
          true -> {:cont, nil}
        end
      end)
    end)
  end

  defp probability(low, high)
       when is_integer(low) and is_integer(high) and low >= 0 and high >= low,
       do: 1 - 1 / (2 + min(max(low, 5), (high - low) / 2))

  defp probability(_, _), do: raise(ArgumentError, "invalid collection sizes")

  @doc "Generate distinct elements in draw order, keeping duplicate attempts on the tape."
  def unique(g, low, high) do
    p = probability(low, high)

    grouped({:unique, TestCase.shape(g)}, fn tc ->
      distinct(tc, g, low, high, p, MapSet.new(), 0, [])
    end)
  end

  defp distinct(tc, g, low, high, p, seen, retries, acc) do
    n = MapSet.size(seen)

    if TestCase.more?(tc, low, high, p, n, retries > max(3, 2 * n)) do
      x = Generator.draw!(g, tc)

      if MapSet.member?(seen, x) do
        distinct(tc, g, low, high, p, seen, retries + 1, acc)
      else
        distinct(tc, g, low, high, p, MapSet.put(seen, x), retries, [x | acc])
      end
    else
      Enum.reverse(acc)
    end
  end

  @doc "Sample positions without replacement, preserving equal values at distinct indices."
  def select(xs, low, high, opts \\ []) do
    opts = Keyword.validate!(opts, ordered: false, values: nil)
    n = length(xs)
    high = min(high, n)
    p = probability(low, high)
    values = opts[:values]
    if values && MapSet.size(MapSet.new(xs)) != n, do: raise(ArgumentError, "duplicate keys")

    grouped({:select, opts[:ordered], TestCase.shape(values)}, fn tc ->
      picks = pick(tc, Enum.with_index(xs), n, values, low, high, p, 0, [])

      cond do
        values -> Map.new(picks)
        opts[:ordered] -> picks |> Enum.sort_by(&elem(&1, 1)) |> Enum.map(&elem(&1, 0))
        true -> Enum.map(picks, &elem(&1, 0))
      end
    end)
  end

  defp pick(_, [], _, _, _, _, _, _, acc), do: Enum.reverse(acc)

  defp pick(tc, left, n, values, low, high, p, i, acc) do
    if TestCase.more?(tc, low, high, p, i) do
      {{x, index}, rest} = List.pop_at(left, TestCase.index(tc, n))
      item = if values, do: {x, Generator.draw!(values, tc)}, else: {x, index}
      pick(tc, rest, n - 1, values, low, high, p, i + 1, [item | acc])
    else
      Enum.reverse(acc)
    end
  end
end
