# Swift · semantical

## Test a threshold in Swift Testing

Use the Hegel test attribute to fix the seed and budget. Discard odd values
before evaluating the expectation.

[Add the Swift package](#add-the-swift-package)

```swift
import Hegel
import Testing

@Test(.hegel.seed(7).testCases(100))
func example() throws {
    try property { tc in
        let x = try tc.draw(.integers(in: 0...100))
        try tc.assume(x.isMultiple(of: 2))
        #expect(x < 17)
    }
}
```

### What to expect

Run this test with Swift Testing. An even value of 18 or more breaks the
expectation. The assumption excludes 17.

---

## Add the Swift package

Use `.package(path: "implementations/swift/semantical")` and
`.product(name: "Hegel", package: "semantical")`.

See the [shared guide](../README.md) for package tests and replay limits.

## Why does sharing the limit change the result?

Run the [meter example](../README.md#why-does-sharing-the-limit-change-the-result)
with `.build/debug/Check` from here. With shrinking disabled,
the first failing packet keeps all three readings, 7, 3 and 3.
Enable shrinking with a zero lower threshold to see the
[empty packet](../README.md#when-does-an-empty-packet-fail).
Try the [positive threshold](../README.md#why-keep-one-reading) to see why
the same reducer sometimes keeps one reading.

## Does the count belong in the total?

Use `.build/debug/Check` from this directory for the
[replay example](../README.md#does-the-count-belong-in-the-total).
The `counted-sum` check adds the two readings 3 and 4. Both the length
and the unused final choice stay outside the total.
