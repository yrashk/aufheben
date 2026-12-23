alias Hegel.{Generators, TestCase}

defmodule Leaves do
  def count({left, right}), do: count(left) + count(right)
  def count(n) when is_integer(n), do: 1
end

leaf = Generators.integer(min_value: -2, max_value: 2)
# The two subtrees share one budget, even when their depths differ.
tree = Generators.tree(leaf, max_depth: 3, max_leaves: 5)

property = fn tc ->
  value = TestCase.draw!(tc, tree)
  unless Leaves.count(value) in 1..5, do: raise("wrong leaf count")
end

:ok = Hegel.test!(property, seed: 0, test_cases: 64)
IO.puts("64 trees passed")
