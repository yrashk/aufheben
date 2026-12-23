# Ruby · hiasinho

## Describe a die with a generator

Define the two inclusive bounds once. Each call to draw requests a new roll
from that generator.

[Set the Ruby load path](#set-the-ruby-load-path)

```ruby
require "hegel"

die = Hegel.integers(min_value: 1, max_value: 6)
Hegel.test(seed: 7, test_cases: 32) do |tc|
  total = tc.draw(die) + tc.draw(die)
  raise "impossible roll" unless (2..12).cover?(total)
end
```

### What to expect

Run `ruby -Ilib dice.rb` here. Exclude 2 from the legal
totals to catch a pair of ones.

---

## Set the Ruby load path

Use this directory alone on the load path. See the [shared guide](../README.md) for the engine tests and replay limits.
