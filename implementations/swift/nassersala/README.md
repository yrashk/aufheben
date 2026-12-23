# Swift · nassersala

## Fail on the first even value beyond a limit

Pass a filtered generator to `forAll`. The closure throws when the value is at
least 17.

[Add the Swift package](#add-the-swift-package)

```swift
import Hegel

func example() throws {
    let gen = Gen<Int>.int(in: 0...100).filter { $0.isMultiple(of: 2) }
    try forAll(gen, seed: 6) { n in
        if n >= 17 { throw HegelError.internalError("threshold") }
    }
}
```

### What to expect

Call `try example()` from a test. Catch `PropertyFailure` and save its
`reproduceBlob` to rerun the counterexample.

---

## Add the Swift package

Use `.package(path: "implementations/swift/nassersala")` and
`.product(name: "Hegel", package: "nassersala")`.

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
