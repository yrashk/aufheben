# Native Swift scalar engine and two Hegel packages

Both the nassersala and Semantical frontends are **native adaptations** of their respective upstream packages.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

Both projects publish a module called `Hegel`. Choose one local package
in SwiftPM, keeping the parent directory in place. Each uses the same
[Swift engine](Sources/Aufheben) directly. The dependencies are Swift,
Foundation, Swift Testing for the Semantical trait and system zlib.
The conformance harness is a separate build target. Neither library
uses a Rust binary, worker process or stored fixtures.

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
tests. Integer endpoints must fit Int128. Only the discarding printer
is implemented. Full Swift Testing issue annotation, async properties,
state-machine macros and rich generators remain open.

## Verification

Tested on Linux x86-64 with Swift 6.4.2 and zlib. Run from this directory

```bash
root=$PWD/../../fixtures
for dir in . nassersala semantical; do
  (cd "$dir" && swift test && .build/debug/Check "$root"/*.json "$root"/oracle/*.json)
done
```

| Target | Swift tests | Runs | Callbacks | Blob replays | Unsupported |
|---|---:|---:|---:|---:|---:|
| Shared engine | 10 | 462 | 15,515 | 134 | 277 |
| Nassersala | 5 original + 3 local | 462 | 15,515 | 134 | 277 |
| Semantical | 6 original + 4 local | 462 | 15,515 | 134 | 277 |

With no arguments each checker accepts JSON lines. The frontend checkers
exercise the public generators on the common runner. The runner supplies
events and settings directly. API tests separately exercise `forAll`,
`property` and the Swift Testing trait. These are three paths through
one engine. The original bindings remain separate
[0.43.1](../../baselines/reports/nassersala.json) and
[0.53.3](../../baselines/reports/semantical.json) baselines.

With the pinned oracle environment active, run in Bash

```bash
cd ../../properties
base=../implementations/swift
w=$base/.build/debug/Check
n=$base/nassersala/.build/debug/Check
s=$base/semantical/.build/debug/Check
small=(--family affine-copies --family bounded-integral --family integer-byte-window --family integer-tag-window --family boolean --family probability-mantissa --family probability-neighbors --family probability-half --family integer --family integer-tails --family integer-landmarks --family shifted-divisible --family mapped-window --family exhausted --family sparse)
wide=(--family signed-wide-tail --family unsigned64 "${small[@]}")
python differential.py "${wide[@]}" --cases 96 --vary-budget --seed 5749931624241650182 --out /tmp/swift-scalars.json --worker "$w"
python differential.py "${small[@]}" --cases 96 --vary-budget --seed 4769954120007122862 --out /tmp/swift-nassersala.json --worker "$n"
python differential.py "${wide[@]}" --cases 96 --vary-budget --seed 3256911822711393439 --out /tmp/swift-semantical.json --worker "$s"
python recheck.py reports/{swift-scalars,odin-scalars-before,bounded-integral-before,haskell-scalars-third}.json "${small[@]}" --worker "$n" --worker "$s"
python recheck.py reports/{odin-scalars,odin-scalars-before,haskell-scalars-third,bounded-integral-before}.json "${wide[@]}" --worker "$w"
python -S mixed_campaign.py --offline reports/prefix-integers.json --worker "$w"
# Each deliberate corruption should exit 1
for path in "$w" "$n" "$s"; do
  python differential.py --control --family integer --cases 16 --seed 372099174 --out /tmp/swift-control.json --worker "$path"
done
```

The fresh [engine](../../properties/reports/swift-scalars.json),
[Nassersala](../../properties/reports/swift-nassersala.json) and
[Semantical](../../properties/reports/swift-semantical.json) campaigns
matched 1,632, 1,440 and 1,632 programs respectively. The two frontend
paths matched 4,320 historical cases and two reductions. The engine
matched 4,608 historical cases and three reductions, plus 64 mixed
tapes with prefix and malformed controls. See [F89](https://yrashk.com/aufheben/findings.html#F89)
for the initial mutation discrepancy.

### Dependent intervals

Each worker draws two endpoints and then an integer between them. When
a mutation makes the endpoints equal, generation uses the sole legal
value. Explicit replay rejects an out-of-range third choice. Both frontend
test suites cover the [F141](https://yrashk.com/aufheben/findings.html#F141) regression.

All three workers matched 224 fresh traces, 24 historical traces and the reduced case.
Run from `properties` with the worker paths above.

```bash
python differential.py --family dependent --family dependent-edges --family dependent-compact --family dependent-unsigned --family dependent-span --family signed-wide-tail --family unsigned64 --cases 32 --seed 7159486511 --vary-budget --out /tmp/swift-dependent.json --worker "$n"
python recheck.py /tmp/swift-dependent.json reports/dependent-compact-before.json --worker "$w" --worker "$n" --worker "$s"
```

## Limits and attribution

The target is the pinned 0.53.8 observable behavior. Generation includes
homogeneous primitive copy attempts. Search reduces single integers and counted integer sequences
and identifies failures by error type. General multi-choice shrinking, heterogeneous
span groups, recursive and stateful generation, floats, text, collections,
arbitrary precision, databases, target search and multiple failures remain
open. Some settings are declarations only. Derandomization defaults to
seed zero. The codec caps decoded data at 16 MiB and 2²⁰ choices.

The [Nassersala sources](https://github.com/nassersala/hegel-swift/tree/4aa279f81b67a4905a75ab9f6ebad1b86577b302)
are copyright 2026 Nasser Ali Alzahrani, [MIT](nassersala/LICENSE).
The [Semantical sources](https://github.com/Semantical/hegel-swift/tree/5ae3a97bbaa1829662be08beed6f4b5761a20b3f)
are copyright 2026 Semantical, [MIT](semantical/LICENSE). Both packages
retain selected API declarations, generator code and original test bodies.
The native engine uses the [Hegel](LICENSE.hegel) and
[SunPro](LICENSE.expm1) algorithm notices.

### Counted integers

`Draws.countedIntegers(upTo:sized:using:)` returns the count followed by
the elements. The default draw uses the engine directly. Each package
worker passes its own public integer generator. The reducer targets
count-based predicates on a single sequence, with positive minima through
ten and empty minima tested through upper bound 32. It does not infer
counted structure from an arbitrary loop. The short-tape encoder follows
[miniz_oxide 0.8.9](LICENSE.miniz) for bodies up to 128 bytes. Longer
bodies use zlib and can differ in compressed bytes.
