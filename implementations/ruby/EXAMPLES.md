# More examples

## Which prices belong to the receipt?

The tape below contains `[2, 3, 4, 8]`. A cashier scans two prices.
Would an alarm set at seven ring? Try this inside your property.

```ruby
prices = tc.draw_counted(max_count: 8, sized: true)
raise "over budget" if prices.sum >= 7
```

Use `reproduce_failure: "AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="` with
`Hegel.test`. You get `[3, 4]`, and the alarm rings. The first number
sets the length, and the 8 stays unread. See the
[replay test](test/counted_api_test.rb) for the complete callback.
