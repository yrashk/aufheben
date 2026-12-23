# More examples

## How do you generate a valid index?

<!-- example:dependent-index:2 -->

### Motivation

Drawing a size and an index independently can test the error path more often than a successful lookup.

### The property

For each size from one to eight, draw an index from zero through the size minus one. Looking up that position must return the stored item.

### Implementation

Open [examples/index.rb](index.rb) after completing setup in the manual.

```ruby
require "hegel"

Hegel.test(seed: 7, test_cases: 64) do |tc|
  size = tc.draw(Hegel::Generators.integers(min_value: 1, max_value: 8))
  # A fresh generator uses the size from this trial.
  i = tc.draw(Hegel::Generators.integers(min_value: 0, max_value: size - 1))
  raise "past the end" unless Array.new(size, :item).fetch(i) == :item
end
```

### Run it

```sh
ruby -Ilib examples/index.rb
```

All 64 lookups finish silently.

### Break it

Replace `size - 1` with `size` and rerun. Expect `IndexError`. Restore the original bound.

### Understand the result

Both endpoints are included. At size one, the changed generator can ask for position one. Only position zero exists.

### Explore further

A constant sequence hides a lookup that always returns the first item. Store the position at each index and compare the retrieved value with the drawn index.
