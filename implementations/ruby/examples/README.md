# More examples

## Which prices belong to the receipt?

<!-- example:receipt-prefix:2 -->

### Motivation

A scanner can leave extra data in a recording. Could a spare price trigger the alarm?

### The property

An alarm should ring when the scanned prices total at least seven. Replay a saved failure with the choices `[2, 3, 4, 8]` to check which prices count.

### Implementation

Open [examples/receipt.rb](receipt.rb) after completing setup in the manual.

```ruby
require "hegel"

saved = "AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="
Hegel.test(reproduce_failure: saved) do |tc|
  # The first choice sets the length. Only the next two values are prices.
  prices = tc.draw_counted(max_count: 8, sized: true)
  puts "Scanned #{prices.inspect}"
  raise "over budget" if prices.sum >= 7
end
```

### Run it

```sh
ruby -Ilib ../examples/receipt.rb
```

From any of the three Ruby API directories, expect `Scanned [3, 4]` and an `over budget` exception. The order of the two messages can vary.

### Break it

Change `>= 7` to `>= 8` and rerun. Ruby now reports `reproduction passed instead of failing`. Restore the original threshold.

### Understand the result

The leading two selects the next two prices. Their sum is seven. The last eight remains unread, so the higher threshold no longer triggers the alarm. Replay still expects a failure and reports the change.

### Explore further

Try a threshold of five. Would a scanner that mistakenly summed the count and both prices also trigger the alarm? Which threshold distinguishes the two implementations?
