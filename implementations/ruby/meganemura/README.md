# Ruby · meganemura

## Draw a pair of dice

Use the direct draw API to roll two six-sided dice. Check that their sum lies
between 2 and 12.

```ruby
require "hegel"

Hegel.test(seed: 7, test_cases: 32) do |tc|
  total = tc.draw_integer(1, 6) + tc.draw_integer(1, 6)
  raise "impossible roll" unless (2..12).cover?(total)
end
```

### What to expect

Run `ruby -Ilib dice.rb` here. The check finishes silently. Change 2 to 3 to
make a pair of ones fail.

---

Use this directory alone on the load path. See the [shared guide](../README.md) for the engine tests and replay limits.
