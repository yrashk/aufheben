# Ruby · Hegel.integers

<!-- manual:2 -->

Roll two dice and check the total. Can a legal roll ever score less than two or more
than twelve?

## Set up

Use Ruby 3 with the local library on the load path. Start at the repository root.
Use a fresh Ruby process when switching APIs. Both packages load as `hegel`.

```sh
cd implementations/ruby/hiasinho
```

## Write a property

Open [examples/dice.rb](examples/dice.rb).

```ruby
require "hegel"

die = Hegel.integers(min_value: 1, max_value: 6)
Hegel.test(seed: 7, test_cases: 32) do |tc|
  # Two draw calls give the dice separate choices in the recording.
  total = tc.draw(die) + tc.draw(die)
  raise "impossible roll" unless (2..12).cover?(total)
end
```

Both draws include one and six. Reuse the generator to give both dice the same
bounds. Raising an exception marks a failing roll.

## Run it

```sh
ruby -Ilib examples/dice.rb
```

All 32 rolls pass silently.

## See it fail

Change `2..12` to `3..12` and run again. Two ones now raise `impossible roll`.
Restore the lower limit.

## Try it yourself

Try eight-sided dice. Change both the maximum roll and the largest legal total.

## Test a function

Create `score.rb`. A scoring function should give the same answer in either order.

```ruby
require "hegel"

die = Hegel.integers(min_value: 1, max_value: 6)
def score(a, b)
  a + b
end

Hegel.test(seed: 7, test_cases: 32) do |tc|
  # Draw once per die and reuse the pair when reversing the order.
  a = tc.draw(die)
  b = tc.draw(die)
  raise "order matters" unless score(a, b) == score(b, a)
end
```

```sh
ruby -Ilib score.rb
```

The script exits silently. Replace addition with subtraction. A one and a two would
score −1 in one order and 1 in the other.

## What could still pass?

A score of zero on every roll is independent of order. Fix the score of two ones at two, then require that increasing one die by one increases the score by one. Only increase rolls below six.

## Repeat a failure

To print the recording, add `on_failure: ->(report) { warn report.blob }`
to the options in `Hegel.test` and run the subtraction version.
The recording contains the rolls 5 and 1. Subtraction gives 4 in one order
and −4 in the other.

Replace the options in `Hegel.test` with
`reproduce_failure: "AAIAAAAACgEAAAAFAAoBAAAAAQ=="` and run
`ruby -Ilib score.rb`. This checks just that pair. Expect `order matters`.
Restore addition and Ruby reports `reproduction passed instead of failing`.
Put the seed and case count back to resume testing other rolls.
