# Maintenance

**Native adaptation.** This frontend retains upstream code and runs on a local engine.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

The engine runs on Java 21 using the JDK alone. It implements Boolean
and weighted Boolean draws, binary32 and binary64 values, `integers()`, `longs()`, `bigIntegers()`,
`lists()`, `oneOf()`, `sampledFrom()`, typed and variadic tuples, deterministic case streams, span mutation, filters, mapping,
basic settings, rejection, integer and list shrinking, first-failure reports and mixed integer, Boolean, float, byte and string tape replay.
The [original Java baseline](../../baselines/reports/java.json) runs in
a separate process with the original Rust-backed JNA binding.

## Reproduce

Run `./test.sh` here. It verifies the hashes of the Eclipse compiler
3.40.0, JUnit Console 1.11.4 and Gson 2.13.2 from Maven Central.
Set `JAVA_DEPS` to an absolute directory containing these jars to
reuse a cache. Only test code uses Gson. The application classes
compile separately into `build/main`. Run `./worker.sh` for the
JSON-lines protocol. With the oracle environment active in `properties/`

```sh
python recheck.py reports/java-booleans.json reports/cpp-booleans.json --worker ../implementations/java/worker.sh
python recheck.py reports/java-filter*.json --worker ../implementations/java/worker.sh
python recheck.py reports/java-dependent.json --worker ../implementations/java/worker.sh
python recheck.py reports/java-sums*.json reports/java-sum-bytes.json --worker ../implementations/java/worker.sh
python recheck.py reports/java-scalar.json reports/java-mapped-window.json --worker ../implementations/java/worker.sh
python recheck.py reports/java-lists.json reports/java-list-precision.json --worker ../implementations/java/worker.sh
python recheck.py reports/java-integers*.json reports/java-bigint.json --worker ../implementations/java/worker.sh
```

OpenJDK 21.0.13 passed all 739 frozen runs and 25,261 callbacks. The
verifier fails on any skipped input. All 76 JUnit cases passed, including
adapted tests of UUIDs, recursive generators, floating point, binary and
text bounds, and four original label tests. The native suite generates
probability pairs with Java itself, replays two Rust Boolean failures,
tests invalid probabilities, conflicting forced values, malformed and
non-reproducing tapes, and checks the rejection health check.

Java matched 2,621 programs from 22 versioned reports, including the
[384 fresh cases](../../properties/reports/java-booleans.json).
Java also matched 5,676 generated and nine reduced integer cases, including
128 arbitrary-width programs. It replayed all 198 frozen failures through the
public API, checking mapped and list results against the original
failure predicates. The scalar and list failure traces include every shrink attempt. Java matched 1,231 list programs from 19 versioned reports
and 96 further precision cases.
Another 403 Boolean inputs from six early reports without version
metadata matched when regenerated with libhegel 0.53.8.

## Attribution and limits

The source is based on the [MIT Java frontend at d5c3c738](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/java/shared/src).
See [LICENSE.hegel](LICENSE.hegel). The generator interfaces, classes
under `generators/`, tuple records, selection, collection, recursion and tuple factories, reports, failure and exception classes, label
constants, `LabelTest` and parts of `RecursiveGeneratorTest` and `UuidGeneratorTest` derive from that source. Label hashing and
the filter attempt limit are local. The case stream, runner, tape
codec and test adapter are implemented in Java here.

The public API is partial. There is no JUnit extension yet. Pretty
printing, generator spans and settings are limited. The shrinkers cover single integer
choices (including mapped values) and variable lists with minimum
lengths from zero through five and integer elements in 0…hi. List
search is tested for positive sum thresholds. Other shapes stop at
the first failure. Failure identity currently uses the exception class. Mutation has been
compared for flat lists, dependent draws, sets, maps and nested records. Replay keeps
the incoming blob. New compressed failures can differ in bytes from
Rust ([F40](https://yrashk.com/aufheben/findings.html#F40)).
Other generator families,
database, targeting, stateful testing and observation APIs are open.

## Finite collections and Java maps

The public API includes permutations, subsequences, samples, unique
lists, sets and maps. [The portable campaigns](../../properties/DIFFERENTIAL.md#dictionary-capacity)
exercise sets, unique lists, permutations, subsequences and dictionaries.
The native worker keeps two distinct map programs.

* `dict` samples from remaining keys and interleaves Boolean draws using
  the native collection and primitive APIs. This matches the portable oracle.
* `java-map` uses `maps(sampledFrom(keys), booleans())`. A duplicate key
  retries the entry, as in [the original](https://yrashk.com/aufheben/findings.html#F47).

Run `python compare_maps.py` here after `./test.sh` and preparing the
[Java baseline](../../baselines/README.md). Pass the same `--cache`
directory if using a custom baseline cache. Only this optional comparison
runs the Rust-backed Java worker alongside the native one.

## Recursive generators

Java implements `recursive()`, `maxDepth()`, `maxLeaves()` and `deferred()`.
Four tests adapted from the original recursive suite use a fixed seed in
place of the database setting. The native size model tracks observed
branch arity, abandoned attempts and repricing. The default handles
completed retries like the Java binding. A leaf budget violation
explicitly retries. A completed but mispriced tree restarts directly.

The worker uses this default for `java-tree`. For `tree` it opts into
`retryAfterFinish()` to match the pinned Python oracle (F48). The
seed-7 test guards both outcomes. The comparison command above also
checks the public API against 241 original Java tree runs. Recheck the
portable traces from `properties/` with

```sh
python recheck.py reports/java-tree*.json --worker ../implementations/java/worker.sh
```

The differential campaigns cover binary integer trees. Recursive
shrinking and arbitrary mutually recursive structures remain open.

## UUIDs and IP addresses

`uuids()` generates non-nil UUIDs and supports `.version(1)` through
`.version(5)`. `ipAddresses()` generates mixed addresses or restricts
them to `.v4()` or `.v6()`. The engine records unsigned words and network
offsets before formatting. It uses the ordered special-purpose networks
from Hegel's `special.rs` under [LICENSE.hegel](LICENSE.hegel). Two Rust
failure blobs exercise the highest offsets in selected networks. The
worker composes the portable nil and IPv4 subnet variants separately.
Neither selector is present on the original Java generators.

Run from `properties/` after building Java

```sh
python recheck.py reports/java-addresses.json --worker ../implementations/java/worker.sh
```

## Binary arrays

`binary().minSize(a).maxSize(b)` draws an inclusive-length `byte[]`.
A single byte choice stores the original contents independently of the
mutable array. The tape codec reads and writes length-prefixed byte
payloads. Tests replay both raw and compressed Rust failures and reject
truncated, negative and incompatible lengths. The generator and the
arbitrary-size test derive from the MIT Java frontend's `BinaryGenerator`
and `GenerationQualityTest`. Byte-specific shrinking remains open.

From `properties/` run
`python recheck.py reports/java-binary.json --worker ../implementations/java/worker.sh`.

## Unicode strings

`text()` and `characters()` sample Unicode scalars. Lengths and replay
tapes count code points, including supplementary characters. The native
engine uses ordered intervals and the global example strings from Hegel
under [LICENSE.hegel](LICENSE.hegel). The public generator and size
test derive from the Java frontend's `TextGenerator` and
`GenerationQualityTest`. The public API rejects an empty alphabet with
positive maximum size. The portable worker follows Python's empty-string
shortcut in [F04](https://yrashk.com/aufheben/findings.html#F04).

The generated comparisons cover alphabets, ranges, codec limits, and
explicit inclusions and exclusions. Category filters use the JDK Unicode
tables. Category parity across Unicode versions and string shrinking
remain open. Recheck from `properties/` with

```sh
python recheck.py reports/java-text.json --worker ../implementations/java/worker.sh
```

## Floating point

`floats()` returns Java `Float` and `doubles()` returns `Double`.
The generator classes and parameter checks derive from the MIT Java
frontend. Four tests adapt `FloatVsDoubleTest` and `GenerationQualityTest`.
The Java sampler draws a category using per-case weights, samples
magnitudes and signs within bounds, and stores the raw binary64 choice
before finite width conversion. The public width-32 generator narrows
NaN payloads like the original Java API. See [F50](https://yrashk.com/aufheben/findings.html#F50)
for the portable adapter's handling of NaNs.

From `properties/` run

```sh
python recheck.py reports/java-floats-before.json reports/java-normal-seam.json --worker ../implementations/java/worker.sh
```

Float shrinking, arbitrary mixed generators, exclusive bounds and
nondefault flags still need broader differential coverage.

### Mixed replay

The [mixed campaign](../../properties/README.md#mixed-primitive-replay)
checks generation, public failure replay and re-encoding of all five
primitive types together. The JUnit suite also replays two minimized Rust
tuple failures through the typed API. The [unbounded campaign](../../properties/reports/mixed-unbounded.json)
includes a width-32 NaN payload control for [F53](https://yrashk.com/aufheben/findings.html#F53).
Arbitrary tuple shrinking remains open.

The [fixed pair checks](../../properties/README.md#fixed-pair-worker-rechecks)
cover one fixed-size collection with two integers in 0…hi and a positive
sum threshold. The reducer confirms failures, replays interrupted attempts
and redistributes values. The worker can also replay a shorter failing
prefix and return its consumed choices.

### Shrinking required lists

A variable list requiring three or more items now enters the reducer.
The engine tries deletions between repeated windows of up to four choices.
Matching windows must agree about which continuation flags were forced.
Different deletions can interrupt at the same prefix. Each interruption
appears in the trace, even when the final list is unchanged.

The [saved list checks](../../properties/README.md#checking-the-saved-list-regressions)
and 528 varied-budget sum programs matched 667 traces in total, with
495 independent replays and 495 raised thresholds. General predicates
and nested list reduction remain open.

### List pass order and replay

All [114 saved histories](../../properties/README.md#strict-list-replay-after-a-threshold-change)
matched, including the probe after deleting an item at seed 1451900.
All 55 failure tapes reproduced and showed a passing callback when the
threshold increased. The seven focused checks also exercise unused
choices, malformed tapes, changed bounds and a missing predicate.

### Forced decisions during replay

For a variable list with one or two elements, the tape `[false, 1, true, 1]`
replays two ones. The minimum forces the first continuation and the
maximum supplies the missing stop. A forced slot may hold a different
choice type and still advances the cursor. The worker emits the canonical
flags in its replay result. Optional slots must be Booleans, elements must
respect their bounds and truncated shrink candidates still interrupt.
See the [21 replay probes](../../properties/list_markers.py) for
[F220](https://yrashk.com/aufheben/findings.html#F220).

### Counted sequences

The local extension `tc.drawCounted(maximum, sized)` returns a list of
big integers. Its size is drawn first and recorded separately from the
elements. With sizing enabled each element is bounded by the maximum
divided by the count, rounded down.

```java
var report = Hegel.run(tc -> {
    var xs = tc.drawCounted(6, true);
    tc.assume(xs.size() % 3 == 0);
    if (!xs.isEmpty()) throw new AssertionError();
}, new Settings().seed(55).testCases(32));
```

This failure reduces to three zeros. Use one sequence and a predicate on
the count alone. The reducer handles maxima through 65 when zero fails
and through ten for positive minima. The [native tests](src/test/java/dev/hegel/NativeTest.java)
check replay of the reduced failure and all 74 callbacks at seed 16.

## Unused text on replay

A skipped V1 string needs four bytes per declared word. The tape
scanner checks that length, including inside child records. A text
draw also checks Unicode scalar validity and alphabet membership.
The [native regression](src/test/java/dev/hegel/MixedReplayTest.java)
covers both surrogate endpoints, U+110000, 0xffffffff and truncation.

### Open floating-point endpoints

In a float program, `lo_open` and `hi_open` exclude their respective
bounds. Both default to false. The worker steps inward at the requested
width before deriving the minimum nonzero magnitude. This example
leaves a single value, the smallest positive binary32 subnormal.

```json
{"seed":1,"budget":1,"program":{"kind":"float","width":32,"lo":-0.0,"lo_open":true,"hi":2.802596928649634e-45,"hi_open":true}}
```

## Why does sharing the limit change the result?

A meter trips at a total of 13. Keep the seed and budget fixed and
change only how the meter divides a limit of 10 between readings.

```sh
./worker.sh <<'EOF'
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"fail_at":13}}
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"shrink":false,"sized":true,"fail_at":13}}
EOF
```

Both runs draw a count of three. The first draws **7, 3, 3** and trips
the meter. With shrinking disabled, four confirmations and the final
event retain the same readings. Sharing the limit caps each reading at
`floor(10 / 3) = 3`. The second run draws **2, 1, 1** and passes.

To retain the first failure in a native test, call `.shrink(false)` on `Settings`.

## Why keep one reading?

Suppose the meter should always read zero. Send this check to the worker.

```sh
./worker.sh <<'EOF'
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

## Does the count belong in the total?

The saved choices are `[2, 3, 4, 8]`. Read the first number as an
instruction to take two readings. Their total is **7**. The spare 8
drops out of the new recording.

```sh
./worker.sh <<'EOF'
{"op":"replay","program":{"kind":"counted","lo":0,"hi":8,"fail_at":7},"blob":"AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="}
{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":8,"fail_at":7,"fail_through":7,"multiple_of":7},"blob":"AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="}
EOF
```

The count check passes because 2 is below 7. The total check fails
at exactly 7. Both return `[2, 3, 4]` and the same shorter recording.
Change `multiple_of` to 2. The odd total now fails the filter, so the
worker reports an error before checking the failure window.

`tc.drawCounted(8, true)` returns just the readings. Use
`xs.stream().reduce(BigInteger.ZERO, BigInteger::add)` to add them.

## Dependent draws

The worker draws two arbitrary-precision endpoints, then constructs a
third generator bounded by their minimum and maximum. Java matched 2,055
generated and three reduced programs from 24 prior reports and 256 new
varied-budget programs. These include endpoints near the signed 64-bit
boundary and mutation of prior draws. Reproduce from `properties/`.

```sh
python differential.py --family dependent --family dependent-span --family dependent-edges --family dependent-unsigned --cases 64 --vary-budget --seed 8576266687624439494 --out /tmp/java-dependent.json --worker ../implementations/java/worker.sh
```

## List filter worker

OpenJDK 21 with ECJ 3.40.0 passed test.sh (83 tests, 739 frozen runs,
25,261 callbacks and 198 replays). With no javac in this image, compile
the two edition 2 classes and their renamed mutations using
`java -jar build/deps/ecj-3.40.0.jar -21 -proc:none -cp build/main -d build/manual build/manual/*.java`.
Run each with `java -cp build/main:build/manual` and its class name.
Booking and Overlap passed. The mistakes lost minutes at 1 and collided
at 30. The list regression checks nine rejected sums in twenty callbacks.
See the [list campaigns](../../properties/README.md#list-schedules).

The matrix rerun exposed missing second sweeps after in-place counted
reductions. Seed zero with maximum four and failure only at length three
gave 41 callbacks instead of 42. After retaining the unreduced prefix,
84 tests passed with the same frozen totals. The manual programs and
mutations gave the same outcomes. General counted reduction remains open.

## Dependent integers

The worker now draws both endpoints and applies the predicate to the
third draw in generation and replay. The new test checks the 17 calls
needed for 11 valid cases and replays the same blob after raising the
threshold. OpenJDK 21 and ECJ 3.40.0 passed 85 tests, 739 frozen runs,
25,261 callbacks and 198 replays. The previously compiled edition 2
examples passed. BadBooking lost minutes at 1 and BadOverlap collided
at 30. Dependent shrink searches remain outside this worker path.

## Counted totals without shrinking

OpenJDK 21.0.13 and ECJ 3.40.0. The worker now admits the same 0..65
maximum as drawCounted for first failures and no longer caps that mode
at 24 cases. The shrinking modes retain their narrower restrictions.
The regression checks 32 trials and a changed predicate at maximum 11.
Running sh test.sh passed 86 tests, 739 runs, 25,261 callbacks and 198
replays with zero skips. Both edition 2 examples passed. Their mutations
failed at one minute and a handover at 30. The [late totals](../../properties/count_total_history.py)
compare all four confirmations with the final recording.

## Filtered list search

The JSON-lines adapter accepts a sum filter together with a failure
window for zero-based variable lists and fixed pairs. The public engine
already applied rejection before failure. NativeTest checks identical
searches at 9 and 7–11 when keeping multiples of three. The recording
of [2, 7] fails again and passes after the lower limit moves to 10.

OpenJDK 21.0.13 with ECJ 3.40.0, JUnit Console 1.11.4 and Gson 2.13.2
passed 87 tests and 739 frozen runs with 25,261 callbacks, 198 replays
and zero skips. Recompiled the edition 2 tasks and mutations with ECJ
in build/manual. Booking and Overlap passed. The mutations lost one
minute and reported a collision at minute 30. Larger fixed vectors and
signed lists still lack a general exact search.

## Filtered windows between multiples

The worker permits a bounded list failure interval containing no
multiple of a positive filter divisor. The engine still executes
the filter, health checks and invalid budget. NativeTest compares
a signed window with its threshold-free version and checks that
moving either endpoint onto a multiple retains the unsupported
response. General signed list shrinking remains open.

OpenJDK 21.0.13, ECJ 3.40.0 and sh test.sh passed 88 tests, 739 runs,
25,261 callbacks and 198 replays with zero skips. Recompiling both
edition 2 examples in build/manual passed. Whole-hour conversion lost
one minute and inclusive overlap reported a collision at 30. Each
mutation exited 1.

## Signed singleton lists

The worker admits fixed lists of one integer. Hegel.run already selects
IntegerShrink for that tape. General signed lists with multiple slots
remain open. OpenJDK 21.0.13 and ECJ 3.40.0 passed sh test.sh with 88
tests, 739 runs, 25,261 callbacks, 198 replays and zero skips. Both
edition 2 programs passed in build/manual. Whole-hour conversion lost
minute one and inclusive overlap collided at 30. Both mutations exited 1.

## Signed pair histories

BranchPairShrink handles depth zero for equal bounds within ±2^60.
For fixed pairs with equal bounds spanning zero, check interrupted
deletions, sign changes, redistribution and zero probes after either
coordinate changes. Variable lengths remain outside this evidence.

Java 21 and ECJ 3.40 passed 89 tests, 739 runs and 198 replays.
The booking mutation lost a minute at 1 and overlap failed at 30.
Both edition 2 manual tasks passed before mutation.

## Signed pair pass order

Both edition 2 examples passed before mutation.
Java 21 and ECJ 3.40 passed 90 tests, 739 runs and 198 replays.
The booking mutation lost one minute at 1. The overlap mutation failed
at minute 30. The signed list reducer retains its ±2^60 limit.

The worker can expose a rejected callback on explicit replay with
`observe_rejection: true`. Ordinary failure replay still treats a
rejection as nonreproduction. The [pass-order law](../../properties/signed_pair_passes.py)
covers fixed homogeneous signed pairs. Nested pairs and changes in the
number of draws during an inspection remain outside this evidence.

## Forced Boolean replay

OpenJDK 21 and ECJ 3.40.0. `sh test.sh` passed 91 tests, 739 runs, 25,261 callbacks and 198 replays with zero skips. Booking and Overlap passed. Rounding down to hours lost minute 1 and inclusive overlap reported a collision at 30.

Seed 1497001 of `properties/forced_product.py` matched 80 replay requests, including edited integer slots and missing forced tails. The tuple window comparison covers nested integer and Boolean products. Mixed float and text ordering remains unverified.

## Binary32 overflow replay (F489, F490, F499, F501, F502)

Ran `sh test.sh` (Java 21, 92 JUnit tests). The native test replays a negative zero ceiling,
a cancellation tie and the adjacent mantissa, then inverts the predicate.
Both README programs passed with `java -cp build/main` and the source filename. Whole-hour conversion lost minute one and inclusive overlap failed at minute 30.

The [paired campaigns](../../properties/README.md#rechecking-the-endpoint-repair)
matched both seeds on all 29 subsets for this path. These finite tests
cover the selected replay boundaries. They leave general shrinking open.

## Projected scalar float replay

OpenJDK 21.0.13, manual edition 2. Booking and handover passed. Dropping partial hours lost a minute and allowing equality produced a collision at 30.
Run `sh test.sh` here. All 92 tests and 739 corpus runs passed, including 198 replays.

[Worker checks](../../properties/README.md#replaying-generated-winners) exercise 622 scalar float replays on this
path. The worker compares the projected callback with the numeric
failure window and preserves raw choice bits. A missing threshold
keeps unconditional replay. The worker still lacks exact generation
and shrinking across F507–510. Mixed tuple comparisons remain open.

## Float tuple replay

OpenJDK 21.0.13. Both edition 2 examples passed. The booking mutation lost minutes. The handover mutation caused a collision at 30.
Run `sh test.sh` here. 92 tests, 739 corpus runs and 198 replays passed.

[Tuple comparisons](../../properties/README.md#float-tuple-replay-repairs) cover 496 replays per tested path.
The comparator uses exact decimal expansions for finite binary values. An additional invalid threshold between two valid requests verifies that a comparator exception cannot stand in for the intended assertion. These checks do not establish general mixed tuple
generation or shrink parity.

## Scalar and singleton float replay

OpenJDK 21.0.13. Both edition 2 tasks passed. The booking mutation lost minutes. The handover mutation caused a collision.
Run `sh test.sh` here. 92 tests, 739 corpus runs and 198 replays passed.

[Replay checks](../../properties/README.md#scalar-and-singleton-repairs) cover 622 earlier outcomes and 336 new
steps per path. The worker checks binary32 bounds before casting and compares scalar and tuple thresholds with the same numeric routine.
The wire protocol does not distinguish exception types on rejected
requests. Exact shrinking at the largest finite value remains open.
