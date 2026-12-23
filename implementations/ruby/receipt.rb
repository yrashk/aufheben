require "hegel"

saved = "AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="
Hegel.test(reproduce_failure: saved) do |tc|
  # The first choice sets the length. Only the next two values are prices.
  prices = tc.draw_counted(max_count: 8, sized: true)
  puts "Scanned #{prices.inspect}"
  raise "over budget" if prices.sum >= 7
end
