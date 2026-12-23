# More examples

## Nassersala

Use `.package(path: "implementations/swift/nassersala")` and
`.product(name: "Hegel", package: "nassersala")`.

```swift
import Hegel

func example() throws {
    let gen = Gen<Int>.int(in: 0...100).filter { $0.isMultiple(of: 2) }
    try forAll(gen, seed: 6) { n in
        if n >= 17 { throw HegelError.internalError("threshold") }
    }
}
```

Catch `PropertyFailure` and pass the first failure's `reproduceBlob` to
`try replay(gen, blob: blob)`. The package exposes synchronous `forAll`,
`Gen.run`, `map`, `flatMap`, `filter`, `zip`, integer and boolean draws.
The original integer API uses Int and Int64. The local extension
`Gen<Int128>.wideInteger(in:)` also handles unsigned 64-bit intervals.
Selected original tests include a failure
that must shrink to 10 and replay as 10. Async properties, the
HegelTesting extension, output callbacks, labels, state machines and
the full library of generators and laws remain open.

## Semantical

Use `.package(path: "implementations/swift/semantical")` and
`.product(name: "Hegel", package: "semantical")`.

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

The trait captures failing expectations in a task-local attempt. A
failed property throws `PropertyFailure` with the final error and raw
blob. Replay through `.hegel.reproducing(blob)` or the local extension
`property(settings:reproducing:_:)`. The public `Generator` protocol,
`Gen`, type erasure, maps, constants, choices, bounded and one-sided
integer ranges, booleans and basic health checks are covered by selected
tests. The fixed-width generator accepts endpoints that fit Int128. Only the discarding printer
is implemented. Full Swift Testing issue annotation, async properties,
state-machine macros and rich generators remain open.

## Can different recordings contain the same choice?

The two recordings below hold the same large integer. The older writer
switched to system zlib when the recording body reached 1,025 bytes.
Decode both and compare what the current writer saves.

Save this as `Compare.swift` in the shared engine directory. It uses the
internal codec from the debug build so you can inspect both encodings.

```swift
@testable import Aufheben

let old = "AXicY2QAAq7vzECSEQ5HwSgYBcMZwPM6IwAnCgER"
let current = "AXic7dOxDQAACAJBiZ3772orFUOYPxI2eJXNtl8ZgM/Sug4nCgER"
let values = try Tape.decode(old)
print(try values == Tape.decode(current))
print(Tape.encode(values) == current)
```

After running `swift test` on Linux with Swift 6.4.2, run

```sh
swiftc -I .build/debug -I Sources/CZlib Compare.swift .build/debug/libAufheben.a -lz -o .build/compare
.build/compare
```

Expect `true` twice. The first result checks the choices. The second
checks the saved bytes against Rust. Run
`swift test --filter distantIntegerCopies` to exercise the same case
and a 4,096-byte body with a repeated pattern 4,050 bytes apart.

### Do the first and last readings agree?

Replace the code after the import in `Compare.swift` with this example.

```swift
let saved = "AXic7dmxDYBADANAB77KVIzG6ASJDdB31/jceQDXStLHRFb6HK5Uuqbs5Z28Q5IkSZIkSZIkSZIk//hd/Q91qyi4"
let choices = try Tape.decode(saved)
let readings = choices.dropFirst()
print(readings.count)
print(readings.first == readings.last)
print(Tape.encode(choices) == saved)
```

Expect `1024`, `true` and `true`. The first choice holds the count.
The first and last readings are both 65,600. The final copy points
8,171 bytes back into the 8,192-byte body. Run
`swift test --filter distantCountedCopies` to check every reading
and a second recording with a shorter distance of 5,579 bytes.

## Collections and filter retries

The Nassersala package exposes `array(of:count:)`, `element(of:)`,
`oneOf(_:)` and `TestCase.drawCollection(count:element:)`.

```swift
let recipe = array(of: element(of: [1, 2, 3]), count: 2...5)
try forAll(recipe, seed: 123) { xs in
    #expect((2...5).contains(xs.count))
}
```

The Semantical package supports arrays, keyed uniqueness, sets and
permutations. Run this inside a Swift Testing test with `Hegel` imported.

```swift
try property(settings: Settings(testCases: 64, seed: .fixed(123))) { tc in
    let values = try tc.draw(.arrays(of: .integers(in: 0...8), size: 2..<5).uniqued())
    #expect(Set(values).count == values.count)
}
```

The JSON workers use each package's primitive generators. The common
runner composes lists, dictionaries, branches, nested tuples and integer
filters. A filter retains all three attempts when it cannot produce a
value. Dictionary generation supports distinct string keys and Boolean
values. For list sums, the workers generate and shrink one variable-length
array or a fixed pair with an element range starting at zero and a positive
threshold. The total must fit Int128. Failure blobs can be replayed with
a changed predicate.

## Why does sharing the limit change the result?

A meter trips at a total of 13. Keep the seed and budget fixed and
change only how the meter divides a limit of 10 between readings.

```sh
nassersala/.build/debug/Check <<'EOF'
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"fail_at":13}}
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"sized":true,"fail_at":13}}
EOF
```

Both runs draw a count of three. The first draws **7, 3, 3** and trips
the meter. With shrinking disabled, four confirmations and the final
event retain the same readings. Sharing the limit caps each reading at
`floor(10 / 3) = 3`. The second run draws **2, 1, 1** and passes.

To retain the first failure in a native test, pass `shrink: false` to `Options`.

## When does an empty packet fail?

Try the meter example again with `"shrink":true`, `"fail_at":0`,
`"fail_through":13` and `"multiple_of":13`. The first packet still
contains **7, 3, 3**. Its total is 13. The reducer can remove every
reading because zero also passes the filter and falls inside the
failure window. The final draw `[0]` records just the count.

## Why does the third choice stop fitting?

Both packages use the same Swift engine for counted draws. In the
engine package, replay this recording with a shared allowance of 1,026.

```swift
import Aufheben

let saved = Options(seed: 0, reproduce: "AXicY2YAAi5GIMEEoRgZuJhAFBMAAmYALA==")
_ = try check(saved) { tc in
    let values = try tc.countedIntegers(upTo: 1026, sized: true)
    print(values)
}
```

Expect `[2, 1, 513]`. The count of two sets the limit per reading to
513. Change 1,026 to 1,025 and the limit drops to 512. The last choice
now raises `EngineError.invalidTape`. Generation accepts maxima through
1,024. Replay accepts maxima through `Int.max` and checks that the
recorded count fits the remaining choices before building the array.
