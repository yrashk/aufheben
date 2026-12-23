# More examples

## Do both branches share the same leaf budget?

<!-- example:tree-leaves:2 -->

### Motivation

If a tree builder gives each branch its own quota, a small request can produce a surprisingly large result.

### The property

Every generated tree must have one to five leaves. Count terminal values independently by adding the counts of both children. The depth limit alone would allow eight leaves.

### Implementation

Open [examples/leaves.exs](leaves.exs) after completing setup in the manual.

```elixir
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
```

### Run it

```sh
mix run examples/leaves.exs
```

Expect `64 trees passed`. A single integer is also a valid tree.

### Break it

Replace `1..5` with `1..4` and run again. Expect `wrong leaf count` for `{{{2, -2}, 1}, {0, -2}}`. Restore the range.

### Understand the result

The left side has three leaves and the right side has two. The repeated value −2 counts twice because it occupies two positions. Together the branches exactly use the budget.

### Explore further

Set the maximum depth to zero. What is the strongest leaf-count assertion you can make now?
