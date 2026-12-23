# Native Swift engine and two Hegel packages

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
| Shared engine | 35 | 739 | 25,261 | 198 | 0 |
| Nassersala | 5 original + 13 local | 739 | 25,261 | 198 | 0 |
| Semantical | 6 original + 14 local | 739 | 25,261 | 198 | 0 |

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

### Draw between endpoints beyond Int128

Both frontends expose `Gen<WideInteger>`. In Semantical’s API this
property draws two endpoints in the 128-value interval starting at 2¹³⁰.
The third draw must lie between the first two, in either order.

```swift
import Hegel

enum Failure: Error { case outsideEndpoints }
let base = WideInteger("1361129467683753853853498429727072845824")!
let top = WideInteger("1361129467683753853853498429727072845951")!
let endpoints = Gen<WideInteger>.wideInteger(in: base...top)
try property(settings: Settings(testCases: 12, seed: .fixed(0))) { tc in
    let a = try tc.draw(endpoints)
    let b = try tc.draw(endpoints)
    let interval = min(a,b)...max(a,b)
    let c = try tc.draw(Gen<WideInteger>.wideInteger(in: interval))
    guard interval.contains(c) else { throw Failure.outsideEndpoints }
}
```

For the [Nassersala version](nassersala/Tests/HegelTests/Native.swift),
`wideDependentInterval` packages the same three draws in a generator for
`forAll`. Measured as offsets from the lower bound, callback ten gives
`[66, 14, 52]`. Copying one endpoint onto the other leaves a single legal
third value. The next two callbacks give `[14, 14, 14]` and `[66, 66, 66]`.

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

To reproduce the comparisons, run in Bash from `properties/` with the
pinned oracle environment. The negative cases in the saved
[nested campaign](../../properties/reports/swift-nested-before.json)
led to the structural span fix in F156.

```bash
base=../implementations/swift
w=$base/.build/debug/Check
n=$base/nassersala/.build/debug/Check
s=$base/semantical/.build/debug/Check
python differential.py --family list --family list-boundaries --family list-saturation --family list-precision --family fixed-vector-copies --family flags --family palette --family product --family records --family permutation --family subsequence --family repeated-populations --family dict --family dict-capacity --family flatmap --family filter --family filter-boundaries --family discard --cases 48 --vary-budget --seed 1451771 --out /tmp/sw177.json --worker "$w"
python differential.py --family nested --family nested-limits --family nested-alias-paths --family branch --family alias-branches --family mixed-records --family set --family unique --family unique-pressure --family unique-precision --cases 64 --vary-budget --seed 1451773 --out /tmp/sw178.json --worker "$w"
python recheck.py /tmp/sw177.json /tmp/sw178.json reports/swift-nested-before.json reports/zig-filter-before.json reports/{clojure-flatmap-before,cpp-dict-before,java-dict-capacity,repeated-populations}.json --worker "$w" --worker "$n" --worker "$s"
python recheck.py reports/{erlang-sum-before,elixir-list-before,elixir-deletion-before,sum-continuation-before,sum-required-triples-before,sum-pairs-before,sum-triplets-fresh,java-sums-fixed,java-sum-bytes,fixed-pair-wide}.json --replay-only --check-fixed --worker "$w" --worker "$n" --worker "$s"
python -S mixed_campaign.py --offline reports/prefix-integers.json --worker "$w" --worker "$n" --worker "$s"
python mixed_campaign.py --integer-tapes --cases 128 --seed 1451774 --worker "$w" --worker "$n" --worker "$s"
```

## Limits and attribution

The target is the pinned 0.53.8 observable behavior. Generation includes
copy attempts across repeated primitive and composite spans. Search reduces
single integers, child stream integers, counted integer sequences and the integer arrays
described above. It identifies failures by error type. General
multi-choice shrinking, general recursive and
stateful generation, general floating-point shrinking, general text shrinking, arbitrary dictionary generators,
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
[miniz_oxide 0.8.9](LICENSE.miniz) for bodies up to 8,192 bytes. Longer
bodies use zlib and can differ in compressed bytes.

### Why does the third choice stop fitting?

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

### How the Swift encoder matches compressed recordings

The [31-reading regression](../../properties/README.md#replay-signed-lists-across-a-compression-boundary)
illustrates why two checks matter. Decoding must give back the readings,
and encoding must reproduce the recording byte for byte. A code in the
DEFLATE header would take eight bits. The shared Swift writer redistributes
lengths to fit seven bits, breaking frequency ties by symbol. Run
`swift test --filter limitedHeaderWidths` from this directory to check both
directions.

The matcher searches groups of three candidates and checks for a
longer match at the next byte through length 127. The native regression
uses 291 zero bytes in a 300-byte tape body, exercising the length-258
symbol with no extra bits. All three Swift paths matched all 321 traces and
failure blobs in the two reports, including the reduced witness.
To repeat from `properties/` after building, run

```bash
base=../implementations/swift
python report_matrix.py reports/branch-blocks-before.json reports/branch-blocks.json \
  --out /tmp/swift-blocks.json --worker swift "$base/.build/debug/Check" \
  --worker nassersala "$base/nassersala/.build/debug/Check" \
  --worker semantical "$base/semantical/.build/debug/Check"
```

### Collection campaign results

Each checker matched 2,052 generated cases, six reductions, 906 list blob
replays and 906 changed predicates. The replay-only run skipped 414
nonfailures. The mixed-tape checks covered 64 saved programs (21 raw,
43 compressed) and 128 fresh programs (51 raw, 77 compressed).

### Shrinking integer arrays

For the required-prefix regression, try a list of three to four integers
in `0...2` at seed 1451875 with budget one. Failing when the sum reaches
two yields `[0, 0, 2]`. Three different cuts interrupt generation after
the same five choices. The [engine tests](Tests/EngineTests/Engine.swift)
check those callbacks, the transfer of values between elements, and
self-hosted pair thresholds. Both frontends exercise shrinking and replay
through their own public array generators.

With hegeltest 0.6.1 and libhegel 0.53.8, each of the three workers
matched the following checks. Each replay was also checked with a
changed predicate. Counts are per command and may overlap.

| Inputs | Generated | Reductions or witnesses | Replays |
|---|---:|---:|---:|
| Required elements and 11 varied-budget sum families | 636 | 3 | 465 |
| Pair limits, cache and numeric boundaries | 480 | 19 | 303 |
| Redistribution regression | 36 | 1 | 35 |
| Fresh required elements | 20 | 0 | 20 |

Run in Bash from `properties/` after building the three checkers. The
[required elements campaign](../../properties/README.md#required-list-elements-and-repeated-choices)
describes the independent inputs.

```bash
base=../implementations/swift
w=$base/.build/debug/Check
paths=(--worker "$w" --worker "$base/nassersala/.build/debug/Check" --worker "$base/semantical/.build/debug/Check")
python differential.py --family sum --family sum-span --family sum-nonempty --family sum-min-two --family sum-triplets --family sum-pairs --family sum-wide-pairs --family sum-byte-boundaries --family sum-continuation --family sum-required-triples --family sum-required-four --cases 48 --seed 1451871 --vary-budget --out /tmp/sf187.json --worker "$w"
python recheck.py reports/{list-minima-before,ruby-list-minima-before,list-minima-multiple}.json /tmp/sf187.json --replay --check-fixed "${paths[@]}"
python recheck.py reports/{pair-limit,pair-cache,fixed-pair-wide,fixed-pair-fresh,fixed-pair-bytes}.json --replay --check-fixed "${paths[@]}"
python recheck.py reports/nim-redistribution-before.json --replay --check-fixed "${paths[@]}"
python list_minima.py --worker "$w" --seed 2451900 --cases 20 --out /tmp/sw190fresh.json
python recheck.py /tmp/sw190fresh.json --replay --check-fixed "${paths[@]}"
```

### Shrink order after sorting a pair

The [fixed-pair regression](../../properties/reports/pair-order.json)
uses seed `8802065995614469676`, a budget of three and a sum threshold
of seven on two integers in `0...9`. Sorting improves `[6, 5]` to `[5, 6]`,
so the next sweep prioritizes sorting. The following probes have their
own priority. The [engine test](Tests/EngineTests/Engine.swift) checks
the last four of 37 callbacks. The property receives `[0, 1]`, then two
attempts stop after the first choice of seven, then `[0, 7]` replays.

### Shrink order after deleting an element

At seed 1451900 and budget three, fail when three to five integers in
`0...3` sum to at least nine. The smallest failing array is `[3, 3, 3]`.
The [engine regression](Tests/EngineTests/Engine.swift) checks the
total of 198 callbacks and compares the six probes
after the accepted deletion on callback 131. The first probe must be
`[3, 0, 3]`. Trying `[1, 1, 1]` first exposes a difference even when
the final failure blob agrees.

From `properties/`, compare both adapted frontends with the reference.

```bash
base=../implementations/swift
python recheck.py reports/{list-multiple-high-before,list-minima-extra,list-extra-boundary,pair-cache,pair-limit,fixed-pair-wide}.json --replay --check-fixed --worker "$base/nassersala/.build/debug/Check" --worker "$base/semantical/.build/debug/Check"
```

Both adapted paths matched 114 variable-list histories and 115
fixed-pair histories, including one reduction and 20 saved witnesses
across the two sets. Each frontend reproduced all 88 failures, then
returned the exact passing callback and consumed tape on all 88
raised thresholds.

### Binary trees

Nassersala exposes a free `binaryTree(depth:leaves:leaf:branch:)`
function and Semantical exposes the same arguments through
`Generator.binaryTree`. Both draw two child values in order and call
the branch function once to combine them. The [worker](Sources/Conformance/Harness.swift)
builds nested integer trees. The native tests use addition to distinguish
the first discarded leaf from the final pair during failure replay.
These bounded binary trees do not cover arbitrary recursive shrinking.

## Scalar integers beyond Int128

Both frontends offer the following local extension through `import Hegel`.

```swift
let lo = WideInteger("170141183460469231731687303715884105727")!
let hi = WideInteger("170141183460469231731687303715884105729")!
let generator = Gen<WideInteger>.wideInteger(in: lo...hi)
```

Pass this generator to Nassersala’s `forAll` or Semantical’s `tc.draw`.
Decimal input, comparison, generation and replay support arbitrarily
large signed magnitudes subject to memory and tape limits. The sampled
width distribution uses a floating-point CDF. Reduction translates
one-sided intervals to signed distances before calling the Int128
reducer. The worker restricts generation of failing programs beyond Int128 to spans
below Int128.max and divisors to UInt64 magnitudes. Wider reductions,
wide collection elements and exact compression for bodies over 8,192
bytes remain open.

Replay accepts wider intervals because it checks the recorded choice
directly. From the Swift directory, the following request replays
2¹³⁰ + 14 at the upper endpoint. Replace `nassersala` with `semantical`
to run it through the other frontend.

```sh
echo '{"op":"replay","blob":"AXicY2QAAi5BIMHHgApYAANpAC8=","program":{"kind":"integer","lo":0,"hi":["integer","1361129467683753853853498429727072845838"],"fail_at":0}}' | nassersala/.build/debug/Check
```

The final event says `fail`. Adding `"fail_through":1` to the program
changes it to `pass`. Lowering the input bound `hi` to 1 excludes the
recorded choice and returns an error.

From `properties/`, with Swift 6.4.2 and the pinned oracle environment

```bash
n=../implementations/swift/nassersala/.build/debug/Check
s=../implementations/swift/semantical/.build/debug/Check
families=(--family integer-i128-seam --family i128-failure --family bigint
          --family wide-offset-failure --family wide-residue
          --family replay-block-width --family replay-block-pattern)
python differential.py "${families[@]}" --seed 1451996 --vary-budget --cases 48 --out /tmp/sw199n.json --worker "$n"
python differential.py "${families[@]}" --seed 1451997 --vary-budget --cases 48 --out /tmp/sw199s.json --worker "$s"
python recheck.py /tmp/sw199{n,s}.json --replay-only --check-fixed --worker "$n" --worker "$s"
```

All 336 generated inputs per frontend matched. Both paths replayed all
466 failing programs from the combined campaigns. Each also passed 466
controls that changed the predicate while preserving the original tape.
The other 206 programs had no failure to replay.

## Removed replay predicates

The checker reserves unconditional failure for tuple and tree replay
probes. Removing `fail_at` from a counted, integer, affine or list
program now produces an error. Moving an existing threshold beyond
the recorded value still returns a passing event and the consumed
choice tape. This fixes F111 in the shared Swift checker.

From `properties/`, run the three paths with the pinned Python oracle

```bash
base=../implementations/swift
paths=(--worker "$base/.build/debug/Check" --worker "$base/nassersala/.build/debug/Check"
       --worker "$base/semantical/.build/debug/Check")
python counted_replay.py reports/counted-replay.json "${paths[@]}"
python scalar_replay.py "${paths[@]}"
```

Each Swift checker passed 1,799 counted replay checks, including three
removed-predicate regressions, 128 further removals and 242 changed
thresholds. Each also matched all 1,522 scalar replay variants.

## IP addresses and UUIDs

Both frontends expose these local generators.

```swift
import Foundation
import Hegel

let network = Gen<IPAddress>.ipAddress(.subnet(base: 0xc0000200, prefix: 24))
let either = Gen<IPAddress>.ipAddress(.mixed)
let id = Gen<UUID>.uuid(version: 4)
```

`IPAddress` contains an IPv4 `UInt32` or IPv6 `UInt128`, with the first
octet in the most significant byte. Choose `.ipv4` or `.ipv6` for a single
family. IPv4 subnets require a canonical base and include both endpoints.
UUID versions 1 through 5 set the version and variant bits. Only the
unversioned generator accepts `allowNil: true`.

From `properties/` after building all three checkers

```bash
base=../implementations/swift
n=$base/nassersala/.build/debug/Check
s=$base/semantical/.build/debug/Check
families=(--family ipv4 --family ipv4-boundaries --family ipv6 --family uuid)
python differential.py "${families[@]}" --cases 48 --vary-budget --seed 1452046 --out /tmp/sw204nassersala.json --worker "$n"
python differential.py "${families[@]}" --cases 48 --vary-budget --seed 1452047 --out /tmp/sw204semantical.json --worker "$s"
python report_matrix.py reports/{sbcl-addresses-before,ocaml-addresses-before,rust-addresses}.json \
  /tmp/sw204{nassersala,semantical}.json --out /tmp/swiftaddr204.json \
  --worker nassersala "$n" --worker semantical "$s" --worker swift "$base/.build/debug/Check"
```

Both frontends matched their 192 fresh cases each. The shared checker
and both frontend checkers each matched all 1,158 entries across the
five campaigns, including six reduced examples. The API tests replay
combined address and UUID failures. General address shrinking is open.

### Byte strings and scalar text

Both Swift frontends provide the following generators.

```swift
let bytes = Gen<[UInt8]>.bytes(in: 1...32)
let marks = Gen<String>.text(in: 1...5, from: ScalarDomain(alphabet: "a\u{301}🙂"))
let restricted = try ScalarDomain(codec: "ascii", range: 32...126, exclude: "!")
let token = Gen<String>.text(in: 4...8, from: restricted)
```

Text bounds count Unicode scalars. The default includes all scalars except
surrogates. Explicit alphabets deduplicate code points. The character
filter accepts ASCII, Latin-1 and UTF-8 bounds, inclusions and exclusions.
The worker limits sized requests to 4,194,304 elements. General byte and string shrinking remains open.

From `properties/` with the pinned oracle and both checkers built, each
frontend matched the 320 fresh cases in this comparison.

```bash
n=../implementations/swift/nassersala/.build/debug/Check
s=../implementations/swift/semantical/.build/debug/Check
families=()
for f in binary byte-lengths byte-plateau alphabet alphabet-order text string-boundaries unicode unicode-seams character-filters; do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --cases 32 --seed 1452053 --vary-budget --out /tmp/sw205.json --worker "$n"
python recheck.py /tmp/sw205.json --worker "$s"
```

For standalone replay, both workers matched 320 cases from the same
saved programs. The check compares draws, choice nodes and tape payloads
across raw and compressed envelopes. For nonempty tapes it also requires
rejection after dropping the final choice. Run from `properties/` using
the paths above.

```bash
python address_replay.py reports/clojure-sized.json --worker nassersala "$n" --worker semantical "$s" --out /tmp/swift-sized-replay.json
```

## Binary32 and binary64

Both packages expose `Gen<Double>.floatingPoint(width: 32, in: -1...1)`.
The default width is 64. Binary32 bounds must be exactly representable as
`Float`. The generator returns a `Double` so the caller can inspect the
projected value's bits and retain NaN payloads. For example, replaying
`AAEAAAACNQXqTEdiT84=` with unbounded width 32 gives bits
`0x47ed891d20000000`. The tape holds the original negative binary64
choice. Changing the lower bound to positive zero rejects this tape,
even though the projected value is positive.

Run the comparison from `properties/` with the three checkers built above.

```bash
base=../implementations/swift
paths=(--worker nassersala "$base/nassersala/.build/debug/Check"
       --worker semantical "$base/semantical/.build/debug/Check")
families=()
for f in float32 float64 float-adjacent float-bounds float-extremes float-fraction float-normal-seam float-subnormal float-zero; do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --cases 32 --seed 1452082 --vary-budget --out /tmp/swift208.json --worker "$base/.build/debug/Check"
python report_matrix.py /tmp/swift208.json --out /tmp/sw208both.json "${paths[@]}"
python float_bounds.py "${paths[@]}" --out /tmp/sw208bounds.json
python address_replay.py reports/rust-floats.json --jobs 2 --out /tmp/sw208replay.json "${paths[@]}"
```

The shared checker and each frontend matched 288 varied-budget programs,
864 standalone replays and 36 edge cases including changed bounds. The
corpus covers both signed zeros, infinities, quiet and signaling NaNs,
subnormals and adjacent bounds. These checks exercise generation and
replay. General floating-point reduction remains open.

## Child streams

Use `try tc.clone()` in either package. A child takes four words from its
parent and inherits its sampling weights. Further draws from that child
advance its own stream. A child can itself create another child, up to
100 levels. Use each stream within the callback that created it.

With Nassersala, a failing property can save a nested counterexample.

```swift
let gen = Gen<Int64> { tc in
    let child = try tc.clone()
    return try child.draw(.int(in: 0...127))
}
try forAll(gen, testCases: 64, seed: 52) { x in
    if x >= 13 { throw Witness.threshold }
}
```

Here `Witness` is an error type with a `threshold` case. Semantical
can consume the same tape, `AAEAAAAFAQAAAAAKAQAAAA0=`.

```swift
try property(settings: Settings(), reproducing: ["AAEAAAAFAQAAAAAKAQAAAA0="]) { tc in
    let child = try tc.clone()
    if try child.draw(.integers(in: 0...127)) >= 13 { throw Witness.threshold }
}
```

Both examples intentionally fail with 13. Drawing the integer directly
from the parent rejects the nested tape. The reducer covers one child
chain ending in one or two bounded integers and two siblings with one
integer each. Different pair bounds must both start at zero. The
search uses exact wide offsets and limits distances to `Int128.max / 8`.
More general stream trees can generate and replay without minimization.

Run from `properties/` with hegeltest 0.6.1 and libhegel 0.53.8.

```bash
base=../implementations/swift
paths=(--worker "$base/.build/debug/Check" --worker "$base/nassersala/.build/debug/Check" --worker "$base/semantical/.build/debug/Check")
families=()
for name in $(python -c 'import json; print(*[k for k in json.load(open("reports/matrix.json"))["workers"]["nassersala"] if k.startswith("clone-")])'); do
  families+=(--family "$name")
done
python differential.py "${families[@]}" --cases 12 --vary-budget --seed 1452106 --out /tmp/swift210.json --worker "$base/.build/debug/Check"
python recheck.py /tmp/swift210.json --replay --check-fixed "${paths[@]}"
python recheck.py /tmp/swift210.json --replay-only --check-fixed "${paths[@]}"
python clone_replay.py /tmp/swift210.json "${paths[@]}"
python recheck.py reports/*clone*before.json --reduced-only --replay --check-fixed "${paths[@]}"
```

Each of the three checkers passed 224 strict failure replays and 224
changed predicates. The remaining 88 inputs produced no failure tape.
Each also passed 1,569 replay edits including 76 draw reschedulings,
129 widened intervals and 129 bounds excluding the saved value. The
nine historical reductions matched, including seven replayable failures
with changed-predicate controls.

### Unused text on a scalar tape

`AAIAAAAAAAAEAQAAAADYAAA=` contains a zero followed by one text
word, 0xD800. A property drawing only the integer can replay the zero.
Drawing the text rejects the surrogate. Truncating the last word makes
even the integer replay invalid because every record must be complete.
The [native tests](Tests/EngineTests/Engine.swift) also cover 0x110000 and 0xFFFFFFFF.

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

## Why keep one reading?

Suppose the meter should always read zero. Send this check to the worker.

```sh
nassersala/.build/debug/Check <<'EOF'
{"seed":38,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":true,"fail_at":1}}
EOF
```

The first packet `[3,1,10,4]` contains three readings totaling **15**.
An empty packet passes. Keeping just the first reading still trips the
meter, and changing that reading to zero makes the check pass. The final
`[1,1]` means one reading of **1**.

Change the seed to `275`. This time the readings are **7, 3, 3**.
Look for the two accepted steps. First the meter still trips on **7**
alone, then it still trips when the reducer lowers **7** to **1**.
The two interrupted `[7]` attempts between them treat 7 as a count
without any readings to follow it.

## When does an empty packet fail?

Try the meter example again with `"shrink":true`, `"fail_at":0`,
`"fail_through":13` and `"multiple_of":13`. The first packet still
contains **7, 3, 3**. Its total is 13. The reducer can remove every
reading because zero also passes the filter and falls inside the
failure window. The final draw `[0]` records just the count.

## Does the count belong in the total?

The saved choices are `[2, 3, 4, 8]`. Read the first number as an
instruction to take two readings. Their total is **7**. The spare 8
drops out of the new recording.

```sh
nassersala/.build/debug/Check <<'EOF'
{"op":"replay","program":{"kind":"counted","lo":0,"hi":8,"fail_at":7},"blob":"AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="}
{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":8,"fail_at":7,"fail_through":7,"multiple_of":7},"blob":"AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="}
EOF
```

The count check passes because 2 is below 7. The total check fails
at exactly 7. Both return `[2, 3, 4]` and the same shorter recording.
Change `multiple_of` to 2. The odd total now fails the filter, so the
worker reports an error before checking the failure window.

`tc.countedIntegers(upTo: 8, sized: true)` includes the count in the
first slot. Use `xs.dropFirst().reduce(0, +)` to add the readings.
