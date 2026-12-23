require "hegel"

Hegel.test(seed: 7, test_cases: 64) do |tc|
  size = tc.draw_integer(1, 8)
  # Both endpoints are included. The last valid position depends on this size.
  i = tc.draw_integer(0, size - 1)
  raise "past the end" unless Array.new(size, :item).fetch(i) == :item
end
