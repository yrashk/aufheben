require "hegel"

Hegel.test(seed: 7, test_cases: 32) do |tc|
  # Two draw calls give the dice separate choices in the recording.
  total = tc.draw_integer(1, 6) + tc.draw_integer(1, 6)
  raise "impossible roll" unless (2..12).cover?(total)
end
