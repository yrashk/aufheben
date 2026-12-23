# More examples

## Can different recordings contain the same choice?

These two recordings each hold one large integer. The older writer used
zlib for this 1,025-byte body. The current writer follows Rust’s choice of
compression codes. Start `iex -S mix` in either Elixir project.

```elixir
old = "AXicY2QAAq7vzECSEQ5HwSgYBcMZwPM6IwAnCgER"
current = "AXic7dOxDQAACAJBiZ3772orFUOYPxI2eJXNtl8ZgM/Sug4nCgER"
choices = Hegel.Tape.decode(old)
{choices === Hegel.Tape.decode(current), Hegel.Tape.encode(choices) === current}
```

Expect `{true, true}`. The first check compares the choices. The second
checks the exact recording you get when you save the old choices again.
Change the last comparison to use the older recording and only the
second answer turns false.

## Keep the first failing total

Can three prices add up to 13 if each price is at most ten? Run
one case with shrinking disabled, then share the ten across the basket.

```elixir
basket = fn shared ->
  body = fn tc ->
    prices = Hegel.TestCase.draw_counted!(tc, 10, sized: shared)
    if Enum.sum(prices) >= 13, do: raise("over budget")
  end

  try do
    Hegel.test!(body, seed: 275, test_cases: 1, shrink: false, print_blob: false)
  rescue
    failure in Hegel.Failure -> Hegel.Tape.decode(failure.blob)
  end
end
{basket.(false), basket.(true)}
```

You get `{[3, 7, 3, 3], :ok}`. The leading 3 counts the prices.
Only 7, 3 and 3 contribute to the total. Sharing the ten caps each
price at three, so the second run passes.

## Keep one price

A basket of free samples should cost zero. Seed 38 gives three prices,
1, 10 and 4. Keeping just the first item still breaks the rule.

```elixir
body = fn tc ->
  if Enum.sum(Hegel.TestCase.draw_counted!(tc, 10)) > 0, do: raise("expected free items")
end

try do
  Hegel.test!(body, seed: 38, test_cases: 1, shrink: true, print_blob: false)
rescue
  failure in Hegel.Failure -> Hegel.Tape.decode(failure.blob)
end
```

The result is `[1,1]`. One item costs one. Removing it
or changing its price to zero makes the check pass.

## Lower the first price

Run the [free sample check](#keep-one-price) again, changing seed
`38` to `275`. The prices are now 7, 3 and 3. The first reduction
leaves a single item priced at seven, recorded as `[1, 7]`.
Changing the price to zero would make the basket free. The smallest
price that still breaks the rule is one.

## Shrink to an empty basket

Suppose a refund should have a negative total. Seed 275 gives three
prices, 7, 3 and 3. Even the empty basket breaks this rule because
its total is zero.

```elixir
body = fn tc ->
  prices = Hegel.TestCase.draw_counted!(tc, 10)
  if Enum.sum(prices) >= 0, do: raise("expected a refund")
end

try do
  Hegel.test!(body, seed: 275, test_cases: 1, shrink: true, print_blob: false)
rescue
  failure in Hegel.Failure -> Hegel.Tape.decode(failure.blob)
end
```

The result is `[0]`, a zero count with no prices.

## Sum the two prices

Try this receipt in `iex -S mix` in either frontend.

```elixir
saved = Hegel.Tape.encode([2, 3, 4, 8])
body = fn tc ->
  total = Enum.sum(Hegel.TestCase.draw_counted!(tc, 8, sized: true))
  if total >= 7, do: raise("over budget")
end

try do
  Hegel.replay_blob!(body, saved, print_blob: false)
rescue
  failure in Hegel.Failure -> Hegel.Tape.decode(failure.blob)
end
```

The result is `[2, 3, 4]`. The count of two selects the prices 3 and 4,
which add up to seven. The spare 8 disappears from the new recording.
Raise the limit to eight and the callback succeeds.
