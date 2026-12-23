require "hegel"

die = Hegel::Generators.integers(min_value: 1, max_value: 6)
Hegel.test(seed: 7, test_cases: 32) do |tc|
  # Two draw calls give the dice separate choices in the recording.
  total = tc.draw(die) + tc.draw(die)
  raise "impossible roll" unless (2..12).cover?(total)
end
