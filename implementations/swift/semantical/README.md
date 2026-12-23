# Swift · property

<!-- manual:2 -->

A parcel locker labels its slots from 0 to 23. Check that walking a full circuit brings you back to the same slot.

## Set up

Use Swift 6.4, Swift Testing and zlib development headers. Keep the parent Swift package in place. Start at the repository root.

```sh
cd implementations/swift/semantical
swift package resolve
```

## Write a property

Create `Tests/HegelTests/Slots.swift`.

```swift
import Hegel
import Testing

@Test(.hegel.seed(7).testCases(60))
func fullCircuit() throws {
    try property { tc in
        // Use a closed range so both midnight and the last hour are reachable.
        let slot = try tc.draw(.integers(in: 0...23))
        #expect((slot + 24) % 24 == slot)
    }
}
```

The test trait fixes the seed and budget. `tc.draw` chooses any valid slot, including both endpoints. The remainder wraps the index back into range.

## Run it

```sh
swift test --filter fullCircuit
```

Swift Testing marks `fullCircuit()` as passed.

## See it fail

Change the divisor from `24` to `23`. From slot 0, a full circuit now lands at 1. Restore `% 24` and rerun.

## Try it yourself

Draw a second integer from `1...10` and add that many full circuits. The destination should stay the same.

## Test a function

Create `Tests/HegelTests/Previous.swift`. Moving backwards needs care because Swift can return a negative remainder.

```swift
import Hegel
import Testing

private func previous(_ slot: Int) -> Int {
    (slot + 23) % 24
}

@Test(.hegel.seed(7).testCases(60))
func backOneSlot() throws {
    try property { tc in
        // Include zero to exercise the wrap to the previous day.
        let slot = try tc.draw(.integers(in: 0...23))
        let before = previous(slot)
        #expect((0...23).contains(before))
        #expect((before + 1) % 24 == slot)
    }
}
```

```sh
swift test --filter backOneSlot
```

`backOneSlot()` passes. Replace `slot + 23` with `slot - 1` and slot 0 yields −1. The range check catches this even though stepping forward still returns 0.

## What could still pass?

There are only 24 legal inputs. A random sample can visit a slot twice and miss another. Enumerate all 24 in a companion unit test, then use generated inputs for sequences of moves.

## Repeat a failure

Rerun the selected test with seed `7` and 60 cases. To replay a single thrown `PropertyFailure`, call `property(settings: settings, reproducing: [failure.blob])` with the original test body. This API accepts only one recording per call.
