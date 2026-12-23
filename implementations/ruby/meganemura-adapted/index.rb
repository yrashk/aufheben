require "hegel"

Hegel.test(seed: 7, test_cases: 64) do |tc|
  size = tc.draw(Hegel::Generators.integers(min_value: 1, max_value: 8))
  # A fresh generator uses the size from this trial.
  i = tc.draw(Hegel::Generators.integers(min_value: 0, max_value: size - 1))
  raise "past the end" unless Array.new(size, :item).fetch(i) == :item
end
