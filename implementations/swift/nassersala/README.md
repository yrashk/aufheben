# Swift · forAll

<!-- manual:2 -->

Check a bicycle rental’s hourly billing. A ride lasting one minute still costs an hour, and an exact hour should never cost two.

## Set up

Use Swift 6.4 with Swift Testing and zlib headers. SwiftPM finds the shared package one directory up. Start at the repository root.

```sh
cd implementations/swift/nassersala
swift package resolve
```

## Write a property

Create `Tests/HegelTests/Billing.swift`.

```swift
import Hegel
import Testing

private enum BillingError: Error {
    case wrongHours(Int)
}

@Test func wholeHours() throws {
    let hours = Gen<Int>.int(in: 0...24)
    // Each generated hour is passed to this throwing closure.
    try forAll(hours, testCases: 60, seed: 6) { h in
        let minutes = h * 60
        let billed = (minutes + 59) / 60
        if billed != h { throw BillingError.wrongHours(h) }
    }
}
```

`forAll` passes a generated whole number of hours to the closure. Multiplication creates an exact boundary. Throwing an error tells the runner which input broke the rule.

## Run it

```sh
swift test --filter wholeHours
```

Swift Testing marks `wholeHours()` as passed.

## See it fail

Change `+ 59` to `+ 60` and rerun. At zero minutes the formula now charges an hour. Restore `+ 59` and run the test again.

## Try it yourself

Try a ride of `h * 60 + 1` minutes. Adjust the expected charge to `h + 1`.

## Test a function

Create `Tests/HegelTests/Ride.swift`. Test both the coverage and the price of partial hours.

```swift
import Hegel
import Testing

private func bill(_ minutes: Int) -> Int {
    (minutes + 59) / 60
}

private enum RideError: Error {
    case invalidCharge(Int)
}

@Test func partialHours() throws {
    let duration = Gen<Int>.int(in: 1...1440)
    // Generate minutes to reach partial hours as well as exact boundaries.
    try forAll(duration, testCases: 100, seed: 6) { minutes in
        let charged = bill(minutes)
        if charged * 60 < minutes || (charged - 1) * 60 >= minutes {
            throw RideError.invalidCharge(minutes)
        }
    }
}
```

```sh
swift test --filter partialHours
```

`partialHours()` passes when the bill covers the ride and one fewer hour would be too short. Replace the function body with `minutes / 60` to see a one-minute ride go unbilled.

## What could still pass?

The calculation takes whole minutes. A caller that drops partial minutes could undercharge before this function runs. Test a trip of 3601 seconds at that conversion boundary.

## Repeat a failure

Rerun the same test with seed `6` and the original case count. To revisit only a failing draw, catch `PropertyFailure`, save `failures.first?.reproduceBlob`, then pass the unwrapped string to `replay(duration, blob: saved)` with the same closure. `forAll` does not persist failures in a database.
