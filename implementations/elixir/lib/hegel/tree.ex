defmodule Hegel.Tree do
  @moduledoc false
  alias Hegel.{Collections, Generator, TestCase}
  import Bitwise
  @grow 0.95

  def generator(leaf, opts) do
    opts = Keyword.validate!(opts, max_depth: 32, max_leaves: 100)
    depth = opts[:max_depth]
    limit = opts[:max_leaves]

    unless is_integer(depth) and depth >= 0 and is_integer(limit) and limit in 1..(1 <<< 64),
      do: raise(ArgumentError, "expected nonnegative depth and positive leaf budget")

    Collections.grouped(:tree, fn tc ->
      target =
        if limit >= 2 and TestCase.tree_branch?(tc, 0.75),
          do: TestCase.tree_target(tc, limit),
          else: 1

      attempt(tc, %{leaf: leaf, depth: depth, limit: limit, target: target}, 0, 0)
    end)
  end

  # Every completed branch has exactly two children. With the reference
  # prior of 0.5 children per 0.25 branches the estimated arity stays 2.
  defp profile(0, _target, tail), do: {0, tail, 1.0}

  defp profile(depth, target, tail) do
    lo = (1.0 - tail) / (1.0 - tail * 2)
    boundary(0, min(depth, 4096), target, tail, lo, level(lo))
  end

  defp level(x), do: 1.0 - @grow + @grow * 2 * x

  defp boundary(i, depth, target, tail, lo, hi) do
    cond do
      hi < target and i < depth -> boundary(i + 1, depth, target, tail, hi, level(hi))
      hi <= target -> {i, @grow, hi}
      lo >= target -> {i, tail, lo}
      true -> {i, tail + (@grow - tail) * ((target - lo) / (hi - lo)), target}
    end
  end

  defp attempt(_, _, 9, _), do: throw({:hegel, :stop_test})

  defp attempt(tc, config, tries, reprices) do
    target = max(1, config.target >>> tries)
    tail = 1.0 / (2 * (2 + tries) - 1)
    {boundary, middle, _} = profile(config.depth, target, tail)
    params = Map.merge(config, %{boundary: boundary, middle: middle, tail: tail})

    case subtree(tc, params, 0, config.limit) do
      :overflow ->
        attempt(tc, config, tries + 1, reprices)

      {result, left} ->
        {_, _, reachable} = profile(config.depth, target, 0.0)
        retry = 2 * (config.limit - left) < target and target <= 2 * reachable

        if TestCase.tree_retry?(tc, retry, reprices >= 2),
          do: attempt(tc, config, tries + 1, reprices + 1),
          else: result
    end
  end

  defp child(tc, params, depth, left),
    do: TestCase.span(tc, :tree, fn -> subtree(tc, params, depth + 1, left) end)

  defp subtree(tc, p, depth, remaining) do
    q =
      cond do
        depth >= p.depth -> 0.0
        depth < p.boundary -> @grow
        depth == p.boundary -> p.middle
        true -> p.tail
      end

    cond do
      TestCase.tree_branch?(tc, q) ->
        TestCase.span(tc, :pair, fn ->
          with {left, remaining} <- child(tc, p, depth, remaining),
               {right, remaining} <- child(tc, p, depth, remaining) do
            {{left, right}, remaining}
          end
        end)

      remaining == 0 ->
        :overflow

      true ->
        {Generator.draw!(p.leaf, tc), remaining - 1}
    end
  end
end
