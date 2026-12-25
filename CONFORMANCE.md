# Conformance and porting gate

The target is the observable behavior of hegeltest 0.6.1 with libhegel 0.53.8
under the settings in each corpus. Keep the oracle isolated from each
implementation. Give workers only a program, a seed and a case budget.
Compare every call in order, including partial choices, constraints, forced
flags, verdicts, phases, final result and replay blob where present.

Record each new finding in [docs/findings.json](docs/findings.json) with a reproducible
example, a comparison against Rust or another binding, and analysis of the
likely cause and remaining uncertainty. Retain the original witness when
recording a fix and link the verification run.

For every port, reproduce the fixtures against pinned Hegel, run the
[shared protocol checks](properties/README.md), run native replay and
self-hosted properties without the oracle, and repeat independent
differential campaigns. Retain minimized failures and review all remaining
gaps before claiming coverage. Finite agreement gives no guarantee on
unseen programs or features in the open column.

## Porting work

See the [source inventory](implementations/PORTS.md) for the official Rust, Python, Go, C++, TypeScript, Java, OCaml, C#
and F# APIs and the community Clojure, Elixir, Erlang, Haskell, Lean, Odin,
Ruby and Swift bindings. Track both Ruby and both Swift projects separately.
Record upstream revision, license, attribution, API and test coverage for
each. Keep ports here under `implementations/`. Preserve compatible public
APIs and implement the engine in each host language, including independent
Rust code for the Rust frontend. Add idiomatic Julia and Nim implementations.
Keep the shared specification and witnesses portable across all ports.

## Racket coverage

| Programs | Evidence | Scope still open |
| --- | --- | --- |
| Case budgets | [1,560 generated inputs](properties/reports/budgets.json) across 26 families, 12 frozen budgets from 1 to 64 | Larger budgets |
| Bounded integers, booleans, dependent bounds, lists | Frozen, differential and self-hosted | Unbounded and weighted integers |
| Integer and affine thresholds, failure windows, divisibility assumptions, list sums | Exact shrink attempts and blob replay on covered predicates, including two or three required positive elements | Larger failing lists, general predicates and composite failure replay |
| Tuples, samples, constants, branches, nested sequences | Generated compositions and frozen traces | Arbitrary nesting across all families |
| Weighted booleans, bytes and Unicode | Frozen and differential, including fixed sizes and forced probabilities | Named Unicode categories, shrinking |
| Permutations, subsequences, dictionaries | Frozen and differential | Keys beyond finite string domains, values beyond flags |
| Unique lists and sets | Integer elements, duplicate retries and interruptions | Other element types, custom equality |
| Exhaustion | Assumptions and interrupted draws, filter health checks and suppression | Time and size limits |
| Counted integer sequences | [Empty minima through bound 32](#counted-failure-histories-with-an-empty-minimum), [positive minima through ten](#counted-minima-of-seven-through-ten) at bounds through ten, divisibility filters and explicit replay | Larger minima, wider bounds, element-dependent predicates |
| Filter and flat map | Divisibility rejection and dependent flag counts | Arbitrary generator callbacks |
| Floats | [1,000 generated inputs](properties/reports/floats.json), both widths, unbounded, integer, [fractional and subnormal intervals](properties/reports/float-rank.json), raw choices and returned bits | Exclusive endpoints, repeated nested floats, shrinking |

## Racket gate results

These historical results describe the initial 33-family campaign.
The standalone suite matched 651 runs, 22,706 calls and 196 failure
replays. The [broad campaign](properties/reports/broad.json) covered 31
families with 1,550 fresh inputs. The [predicate campaign](properties/reports/predicates.json)
added 500 fresh inputs across two families. Both finished with zero trace
differences. The historical audit replayed 3,224 inputs and 12 witnesses.
All 100 inputs from the [divisibility regression](properties/reports/divisible-before.json)
also passed after the fix. The negative controls detected an altered
forced flag and shrank a deliberately false property to 10.

## Continuing coverage

The initial 33 families are a baseline. Each port should contribute portable
properties as it uncovers untested behavior. Keep negative controls and
regression witnesses, and rerun new checks on earlier ports. The
[shared harness](properties/differential.py) adds generated Unicode
alphabets and probability edges. Both Racket and the Python port matched
[200 inputs](properties/reports/edges.json), including variable budgets.
 An empty alphabet has no choice
node, whereas a nonempty alphabet with maximum length zero emits a node.

Track further work across numerical domains, general shrinking and replay,
recursive and stateful programs, collections, Unicode, exceptions, settings,
health checks, observation metadata, database behavior, multiple failures
and target search. Separate platform-specific behavior and nondeterminism
from differences that should reproduce exactly.


[Fractional and one-sided floats](properties/reports/float-bounds.json)
and [full Unicode scalar alphabets](properties/reports/unicode.json) bring
the total to 37 families. Both Racket and Python matched these 365 new cases.
The frozen suite has 684 runs, 23,669 calls and 196 failure replays. See
the [Python test record](implementations/python/README.md) for public API
coverage, which is tracked separately from portable worker results.

The [37-family cross-check](properties/reports/python-37.json) generated
32 fresh cases per family with variable budgets. Python matched all 1,184
inputs against the pinned oracle. Racket replayed the same inputs with
zero differences.

The 38th family exercises recursive binary trees. The [tree campaign](properties/reports/trees.json)
matched 300 generated inputs on Racket, the Python interpreter and the
Python public API. Each program specifies maximum depth, a leaf budget
and integer bounds. The frozen suite now contains 690 runs and 23,861 calls.
General recursive shapes and exact shrink schedules for recursive failures
remain open. The Python frontend has a bounded fallback search for small
recursive counterexamples.

The 39th family probes signed integer windows near powers of two. The
[first 200 inputs](properties/reports/integer-edges-before.json) exposed
102 mismatches on each of Racket, Python and Nim. After correcting uniform
sampling all three ports and the public Python path matched those 200 and
[500 fresh inputs](properties/reports/integer-edges.json). The reduced
[one-call regression](fixtures/oracle/integer-edges.json) brings the total
to 691 runs and 23,862 calls. See [reproduction commands](properties/DIFFERENTIAL.md#integer-windows-at-powers-of-two).
Weighted and arbitrary-precision ranges remain open.

Nim's [240 string and byte cases](properties/reports/nim-strings.json)
exposed a second sampling discrepancy across ports. When a 32-bit index
product falls in the upper rounding interval, a second draw can carry
into the high word. The [reduced regression](fixtures/oracle/unicode-index.json)
uses strings of length zero or one. All four worker paths passed the
original campaign and [400 fresh inputs](properties/reports/unicode-index.json)
after the fix. The suite now has 692 runs and 23,926 calls.

## Native Nim gate

Nim 2.2.4 matched all 692 frozen runs, 23,926 calls and 196 actual failure
replays. Its [audit](properties/reports/nim-audit.json) covers 3,224
historical inputs and 12 reduced witnesses. The [39-family campaign](properties/reports/nim-39.json)
generated 1,248 fresh inputs with variable budgets. Nim, Racket and both
Python paths agreed with the oracle throughout. A negative control
detected all eight injected forced-flag changes. See [the Nim guide](implementations/nim/README.md)
for reproduction and limits. In particular, the typed callback API still
needs general shrinking, replay and rejection handling.

## Native Julia gate and dependent windows

Julia 1.11.9 matched 696 frozen runs, 23,958 calls and 196 failure
replays. Its [audit](properties/reports/julia-audit.json) passed 3,224
inputs and 12 reduced witnesses. The negative control caught all eight
injected forced-flag differences. The [Julia API](implementations/julia/README.md)
still needs general callback shrinking, replay and rejection.

The 40th family checks the constraints and values of each of three
consecutive draws near precision boundaries. The first two determine the
bounds of the third. The [four frozen cases](fixtures/oracle/dependent-edges.json)
cover a range crossing -2^53, a one-case budget above 2^62 and both
signed 64-bit endpoints. [Reproduction](properties/DIFFERENTIAL.md#dependent-integer-windows)
includes a control that changes a bound independently of the drawn value.

Racket, Nim, Julia, Python's direct interpreter and the public Python
frontend all matched the [400 dependent cases](properties/reports/dependent-edges.json)
and [1,280 inputs across 40 families](properties/reports/julia-40.json).

## Unsigned ranges

The [41st family](properties/reports/unsigned64.json) matched 250 inputs
on Racket, Python (both paths), Julia, Nim and the initial Go worker.
[Five boundary programs](fixtures/oracle/unsigned64.json) add 47 calls,
bringing the suite to 701 runs, 24,005 calls and 196 failure replays.
This covers unsigned generation. Shrinking failures on unsigned ranges
and arbitrary-precision generation remain open.

## Native Go gate

Go 1.26.12 with cgo disabled matched 701 frozen runs, 24,005 calls and
196 actual failure replays. [Historical inputs](properties/reports/go-audit.json)
and [1,640 fresh programs](properties/reports/go-41.json) passed. See
[the Go test record](implementations/go/README.md) for public API coverage,
adapted tests, settings limits and the distinction between portable
shrinking and callback shrinking.

All five languages, including both Python workers, passed the 1,640
Go campaign inputs. Go's negative control detected all eight altered
forced flags.

## IPv4 generation

Family 42 checks unrestricted and network-constrained addresses. The
[initial Python campaign](properties/reports/ipv4-before.json) caught
a mutation-span discrepancy in 53 cases. All six worker paths passed
the 240 original and [400 fresh cases](properties/reports/ipv4.json)
after the fix. Nine frozen runs include /31 and /32 networks. The suite
now covers 710 runs, 24,293 calls and 196 failure replays. See
[the minimized witness](properties/DIFFERENTIAL.md#ipv4-addresses).

## IPv6 and mixed versions

All six worker paths passed the [500-input campaign](properties/reports/ipv6.json)
for family 43. Go's public IPAddresses tests now cover both versions
and their mixture. The frozen suite totals 716 runs, 24,485 calls and
196 failure replays. This checks offsets up to 121 bits in the supported
IPv6 networks. General big-integer generation, explicit IPv6 network
filters and IP shrinking remain outside this evidence.

## UUIDs and conditional nil

All six worker paths across Racket, Python, Julia, Nim and Go matched
[500 generated UUID inputs](properties/reports/uuid.json) and the expanded
44-family corpus of 737 runs, 25,157 calls and 196 failure replays.
The [semantic check](properties/test_oracle.py) reconstructs bytes from
the raw choices, including the unversioned zero correction. Racket also
checks the v4 layout independently. This covers Python's public version
range 1–5 and optional nil. Core-only versions, UUID shrinking and the
Go 1.27 public UUID API remain open.

## TypeScript and large integer bounds

All seven worker paths matched [800 generated inputs](properties/reports/typescript-primitives.json)
across eight families. The initial [TypeScript subset](implementations/typescript/README.md)
matched 282 passing runs. See the scalar replay results below for current coverage.

The opt-in bigint campaign found [185 differences in 250 TypeScript inputs](properties/reports/bigint-before.json).
After correcting random byte extraction and sign selection, TypeScript,
Racket and both Python paths matched all 250 and [600 fresh cases](properties/reports/bigint.json).
The [reproduction notes](properties/DIFFERENTIAL.md#bounds-beyond-signed-128-bits)
include the one-draw witness. The oracle checks bounds and choice values
independently. Racket exercises the blob codec on large signed integers.
Go, Julia and Nim lack this general large-integer path. Weighted integer
choices and shrinking over large intervals remain open.

## Scalar shrinking through 16-bit thresholds

The 45th shared family found [38 discrepancies in 200 cases](properties/reports/unsigned-threshold-before.json).
The [two frozen regressions](fixtures/oracle/unsigned-threshold.json)
exercise probe order and acceptance. The native reducers now try the
leading and trailing bytes of a distance wider than eight bits and
progressively longer leading bit strings when other passes stall.
The [semantic test](properties/test_reference.py) checks the minimum and
replays the blob independently.

| Scope | Frozen runs | Calls | Failure blob replays |
| --- | ---: | ---: | ---: |
| Racket, Python, Julia, Nim, Go | 739 | 25,261 | 198 |
| TypeScript | 419 | 14,259 | 134 |

TypeScript skips 320 runs. It now supports raw replay, scalar integer
and mapped thresholds, rejection, failure windows, filter health checks
and exhaustion. Remaining failures in the corpus involve list sums.
General multi-choice shrinking, signed negative thresholds and preservation
of distinct exception origins remain open.

All seven worker paths matched the original 200 cases, [300 fresh wide
threshold cases](properties/reports/unsigned-threshold.json) and
[640 cases across eight scalar families](properties/reports/typescript-shrink.json).
These 1,140 comparisons per path include failed shrink attempts and
acceptance flags. The TypeScript verifier additionally executes each
supported frozen failure from the oracle's raw blob.

## TypeScript lists and the 46th shared family

All seven worker paths matched [450 fresh inputs](properties/reports/typescript-lists.json)
across ordinary lists, list sums and list boundaries. TypeScript now matches
544 frozen runs and 18,768 calls, with all 198 failure blobs independently
replayed. The 195 remaining runs are generation and exhaustion cases.
The native list reducer covers nonnegative integer lists starting at size
zero, including partial choice sequences and continuation probes. General
nested collection shrinking and custom equality remain open.

## Composition and equivalent results

All seven paths matched [850 fresh programs in 17 families](properties/reports/typescript-composition.json).
The 47th shared family tests indistinguishable branch results with distinct
selection paths. TypeScript matched 658 frozen runs and 22,730 calls,
including 198 failure replays. Its [historical audit](properties/reports/typescript-audit.json)
matched 3,224 inputs and 12 reduced witnesses, accounting for 3,208 unique
comparisons after caching. The remaining 81 runs cover IP addresses, trees,
text, bytes and floats. Schema labels, TypeScript-specific transformations
and callback semantics need further independent public API tests.

## TypeScript addresses and recursion

The native TypeScript verifier matched 679 runs, 23,402 calls and all
198 raw failure replays. The remaining 60 cases cover floats, text and
bytes. Fresh [address](properties/reports/typescript-addresses.json)
and [tree](properties/reports/typescript-trees.json) comparisons each
matched 250 inputs. Public IPv6 formatting is checked independently of
the packed portable format. Recursive callbacks have depth and leaf
budgets, with retry and branching probabilities based on observed arity.
Tree shrinking and general recursive callback equivalence remain open.

## TypeScript strings and bytes

All seven native worker paths matched [500 fresh programs](properties/reports/typescript-strings.json)
with variable budgets. The 48th default family exercises lengths around
100, fixed sizes, supplementary code points and the change in character
sampling above 256 distinct scalars. TypeScript matched 707 frozen runs,
24,237 callbacks and 198 blob replays, leaving 32 floating-point runs.
Raw string replay counts code points, and raw byte replay preserves the
original choices if the property mutates its Uint8Array. Compressed blobs
and shrinking failures on these types remain open.

## TypeScript floating-point generation and mixed replay

The TypeScript verifier now requires every program and matches 739 runs,
25,261 callbacks and all 198 recorded failure replays. The historical audit
still matches its 3,224 inputs and 12 reduced witnesses. All 127 native and
selected upstream tests passed. Fresh runs matched all [1,440 inputs across
48 families](properties/reports/typescript-48.json) and [750 float programs](properties/reports/typescript-floats.json).
All seven native worker paths matched [200 more programs](properties/reports/float-adjacent.json)
in the 49th default family, with float bounds one to four representable
steps apart. The [mixed replay oracle](properties/mixed_replay.py) checks
both raw and compressed deterministic input in TypeScript. Output is still
raw. General float, text and byte shrinking, nondeterministic replay and
full frontend behavior are outside the tested scope.

## Integer distribution tails

The 50th default family probes integer intervals across binary64 spacing
changes. Racket, Julia, Go, TypeScript, Ruby, Nim and both Python workers
matched [160 inputs](properties/reports/integer-tails.json). Nim and Python
initially differed on four inputs. The [reduced example](properties/reports/integer-tails-before.json)
is now checked directly by both native test suites. This corrects the
rounding of the inverse distribution before integer conversion.

## List reduction across native engines

The [Ruby holdout](properties/reports/ruby-holdout.json) caught a shared
prefix-order bug. The [wider list campaign](properties/reports/sum-triplets-fixed.json)
also exercises the coarse probe cutoff. Racket, Julia, Go, Nim,
TypeScript, Ruby and both Python paths matched Rust on the 80 sum
inputs from the holdout, its reduced example and all 200 wider inputs.
These checks compare the entire trace, including unsuccessful shrink
attempts. See [probes and prefix order](properties/DIFFERENTIAL.md#list-prefixes-and-coarse-probes).
The reducer still specializes in nonnegative integer lists with a
sum threshold and does not establish general shrinking compatibility.

## Ruby

The [Ruby engine and two API subsets](implementations/ruby/README.md)
matched all 739 frozen runs, covering 25,261 callbacks and all 198
failure replays. Ten native tests and 91 selected
upstream API tests passed on CRuby 3.4.6.

The [initial campaign](properties/reports/ruby-before.json) caught
integer rounding. The [broader campaign](properties/reports/ruby-core.json)
caught nested mutation differences when equal element generators used
different size bounds. Replaying those 240 and 912 inputs and all 480
[holdout inputs](properties/reports/ruby-holdout.json) matched after
correction. Address and UUID generation then matched another 192
[replayed inputs](properties/reports/ruby-addresses.json) and 150
[fresh inputs](properties/reports/ruby-addresses-fresh.json).
The portable campaigns exercise the shared engine. The upstream API
tests exercise each entry point separately.

The [next 96 cases](properties/reports/sum-triplets-fresh.json) found
two more differences. The small-divisor pass skips zero quotients, and
the standalone common-offset pass follows bisection. The corrected
[repeat](properties/reports/sum-triplets-repeat.json) matches all 96.
After the duplicate-group, quotient and ordering corrections, all eight
worker paths matched the combined 376 generated inputs and four reduced
witnesses across the three reports. Use [recheck.py](properties/recheck.py)
as shown in the [comparison instructions](properties/DIFFERENTIAL.md#check-several-workers-against-the-same-live-oracle).

The [tree campaigns](properties/DIFFERENTIAL.md#deeper-recursion-and-leaf-budgets)
cover 164 generated binary tree programs across all eight worker paths.
The Ruby suite separately checks zero-leaf budgets, variable branching,
child lifetimes and errors using the modern binding's API.

Ruby also matched [240 text and binary inputs](properties/reports/ruby-strings.json)
and [256 float inputs](properties/reports/ruby-floats.json). A separate
[832-input campaign](properties/reports/ruby-all.json) exercises all
52 default families with varied budgets. Ruby and Racket both matched
the live oracle on all 832. The Ruby verifier no longer skips
any frozen program. General float, string and recursive shrinking, full
settings support and API parity remain open.

## C# and sparse thresholds

The [native .NET 8 port](implementations/csharp/README.md) matched
739 frozen runs, 25,261 callbacks and 198 failure replays without skips.
The [first campaign](properties/reports/csharp-core.json) found three
differences in 912 inputs. Integer prefix probes now preserve the sign
in every port. All nine worker paths matched the [48-case repeat](properties/reports/sparse-threshold.json).
C# also matched the [200-input holdout](properties/reports/csharp-holdout.json),
[historical audit](properties/reports/csharp-audit.json), 456 earlier sum
and integer-tail inputs and four associated reduced cases. Public API
and shrinking limits are listed in the port README.

Rechecking the core and holdout reports together matched all 1,112 inputs
and the reduced prefix example. C# address generation also matches
[240 new cases](properties/reports/csharp-addresses.json) after correcting
a [UUID mutation label](properties/reports/csharp-uuid-before.json).

All nine worker paths matched the live oracle on [256 float inputs](properties/reports/csharp-floats.json)
and a [648-input holdout across 54 families](properties/reports/csharp-all.json).
The C# native tests also replay the two mixed float, byte and text tapes,
including compressed input. C# emits only raw tapes and has no general
shrinker for those types.

## F# scalar subset

The [native F# library](implementations/fsharp/README.md) matched 398
frozen runs, 13,587 calls and 134 failure replays. It skips 341 runs.
The [five-family audit](properties/reports/fsharp-audit.json) matched
2,015 historical inputs and five reduced examples. After the
[warm-up correction](https://yrashk.com/aufheben/findings.html#F21),
F# and Racket matched 1,032 generated inputs and ten reduced witnesses.
All ten paths passed the new probability-neighbors and repeatability checks.
At this stage the F# port still needed multi-draw mutation, collections,
general shrinking and the other generators and settings listed in its guide.

## F# dependent draws and unsigned mutation

The F# worker now includes related draw mutation, dependent integers,
filters and flatmap. It matched 469 frozen runs, 16,200 callbacks and
134 failure replays with 270 programs skipped. Its [expanded audit](properties/reports/fsharp-six-audit.json)
matched 2,418 generated cases and five reduced examples. A separate
[240-program campaign](properties/reports/fsharp-dependent.json) tested
dynamic bounds, filtering, interruption and dependent Boolean sequences.
The 56th family found [unsigned conversion and mutation errors](https://yrashk.com/aufheben/findings.html#F22)
in Go, Nim and Julia. All ten paths matched all 224 unsigned dependent
cases after correction. This does not cover unsigned failure shrinking.

## F# collections and list shrinking

F# matched 637 frozen runs, 22,058 callbacks and all 198 failure replays.
The 102 skipped runs cover text, bytes, floating point, recursive trees,
IP addresses and UUIDs. The [eight-family audit](properties/reports/fsharp-full-audit.json)
matched 3,224 historical inputs and 12 reduced examples. F# also matched
392 prior sum-triplet inputs and three reduced cases. Racket and F#
matched [448 collection inputs](properties/reports/fsharp-collections.json)
and [192 sum programs](properties/reports/fsharp-sums.json).
List shrinking specializes in nonnegative element sums. See the
[F# guide](implementations/fsharp/README.md) for other limits.

## F# IP addresses and UUIDs

F# matched 673 frozen runs, 23,210 callbacks and 198 replays. It skips
66 programs for recursive trees, floating point, text and binary data.
All ten workers matched the [256-input address campaign](properties/reports/fsharp-addresses.json)
including the new IPv4 boundary family. The [F# address checks](implementations/fsharp/MAINTENANCE.md#addresses)
also cover 606 historical inputs and four reduced examples.

## F# recursive generation

The F# verifier matched 679 runs, 23,402 callbacks and 198 replays.
The [tree campaign](properties/reports/fsharp-trees.json) adds 144
inputs to 842 prior tree checks. Tree reduction remains open.

## F# text and binary data

The [string campaign](properties/reports/fsharp-strings.json) added 288
inputs to 586 saved cases. The verifier matched 707 runs, 24,237 callbacks
and 198 replays, skipping the 32 float runs.

### F# floating-point and replay milestone

On .NET 8.0.34 F# matched 739 frozen runs, 25,261 callbacks and 198
failure replays. Native checks include raw and compressed mixed Rust tapes.
F# also matched 1,702 saved float inputs. All ten workers matched the
[288 float programs](properties/reports/fsharp-floats.json) and
[912 programs across 57 families](properties/reports/fsharp-all.json).
These samples left narrow nonintegral intervals underexplored.

### Float intervals excluding zero

The default suite now has 59 families. On the
[original inputs](properties/reports/float-rank-before.json), the ten
workers at e5ea427 produced 1,090 differing comparisons across 128
generated and two reduced cases. See [F24 and F25](https://yrashk.com/aufheben/findings.html#F24).
After both fixes, all ten workers matched those traces and
[192 fresh ones](properties/reports/float-rank.json). This covers
finite dyadic bounds and narrow subnormal intervals at both widths.
It does not establish general float shrinking or NaN payload equivalence.

### C++20 Boolean subset

GCC 14.2.0 matched 77 frozen Boolean runs and 2,433 callbacks, with 662
other runs skipped. Native tests replay the raw Boolean failure from
test_boolean_boundaries_and_replay. All eleven worker paths matched
[320 generated inputs](properties/reports/cpp-booleans.json) across
five families, including probability-mantissa. The default suite now
has 60 families. See [C++ limits](implementations/cpp/README.md).

### C++ integers and replay

The C++ worker now matches 261 frozen traces (8,118 calls), skipping
478. Separately the verifier replayed 126 integer failures among those
skipped traces and checked each failing draw. It has yet to generate
the corresponding shrink sequences. All eleven workers matched
[320 fresh integer programs](properties/reports/cpp-integers.json)
and [144 landmark cases](properties/reports/integer-landmarks.json).
The default suite now includes 61 families.

### C++ scalar reduction

The native C++ runner matched 390 frozen runs, 13,310 callbacks and 126
integer failure replays. All eleven workers matched [432 fresh programs](properties/reports/cpp-shrink.json)
in nine families, including divisible-window. The default suite has
62 families. The comparisons cover scalar positive thresholds with a
zero in range, rejection, health checks, exhaustion and failure windows.
One-sided ranges excluding zero still need separate checks.

### Positive offsets

All eleven workers disagreed on the two reduced [F26](https://yrashk.com/aufheben/findings.html#F26)
examples. Before the fix there were 512 differences across 64 generated
and two reduced programs. After the fix all eleven matched those traces
and [192 fresh ones](properties/reports/offset-threshold.json). The 63rd
family covers bounded positive intervals and threshold failures.

### Strictly negative failure windows

The 64th family probes negative-only intervals and bounded failure
windows. Across the eleven workers the original 64 generated inputs
and one reduced witness produced 496 differences. With [F27](https://yrashk.com/aufheben/findings.html#F27)
fixed, all eleven matched 512 generated and three reduced inputs across
the positive and negative campaigns. That includes [192 new negative
inputs](properties/reports/negative-window.json). These runs leave
negative counterexamples in ranges spanning zero unverified.

### Mixed-sign ranges and asymmetric endpoints

The 65th family covers negative failure windows in ranges containing
zero. C++ differed on 42 of the first 64 generated programs. See
[F28 and F29](https://yrashk.com/aufheben/findings.html#F28).
After the fixes, all eleven workers matched 832 generated inputs and
five reduced examples across crossing-window, negative-window and
offset-threshold. That includes the [256-input holdout](properties/reports/crossing-window.json).
General disconnected failure sets, changing draw structure and large
integer failure tapes still need independent campaigns.

### C++ affine maps

C++ matched 398 frozen runs, 13,587 callbacks and 134 scalar failure
replays. All eleven workers matched [96 decreasing maps](properties/reports/descending-map.json)
and [240 fresh mapped programs](properties/reports/cpp-mapped.json).
The 66th family exercises negative multipliers and optional parity
assumptions. The C++ native suite also passed under GCC 14.2.0 with
undefined behavior sanitization enabled. Arbitrary callback effects
and changing draw shapes remain outside this comparison.

### C++ dependent integer mutation

GCC 14.2.0 matched 461 frozen traces, 15,483 callbacks and 134 scalar
failure replays, skipping 278 traces. C++ matched 1,008 historical
generated inputs and three reduced witnesses. All eleven workers
matched [256 fresh programs](properties/reports/cpp-dependent.json),
including the new dependent-span family. The default suite now has
67 families. The C++ native suite passed with undefined behavior
sanitization, including strict rejection of mismatched replay choices.
See [scope and reproduction](implementations/cpp/examples/README.md#dependent-integers).

### C++ collection generation and failure replay

The verifier matched 533 frozen traces, 17,735 callbacks and all 198
failure replays. The 206 skipped traces include 64 vector failures
whose final blobs were checked separately. Eleven workers matched
[240 fresh collection programs](properties/reports/cpp-vectors.json)
and [80 uniqueness cases](properties/reports/unique-pressure.json).
The 68th family covers duplicate retries near domain exhaustion.
The C++ rerun across those two reports, 300 older list programs and
256 dependent draws matched 876 inputs.

### C++ vector reduction

The C++ runner matched 597 frozen runs, 20,346 callbacks and all 198
failure replays. It skipped 142 runs. It matched [192 new sum cases](properties/reports/cpp-sums.json)
plus 934 historical programs and three reduced cases. Native tests passed
under GCC 14.2.0 with undefined behavior sanitization. The checked thresholds
allow a one-element failure. Requiring a pair exposes additional probes
that the current reducers miss.

### Bounded pair failures and compressed output

At 262e2ba, eleven workers matched 880 generated cases and three reduced
witnesses each. The [campaign commands](properties/DIFFERENTIAL.md#failures-that-need-at-least-two-positive-elements)
cover Racket, both Python paths, Go, Nim, Julia, TypeScript, Ruby, C#, F#
and C++. The oracle was hegeltest 0.6.1 with libhegel 0.53.8. The new
programs exercise redistribution, joint lowering, suffix probes and
byte-for-byte failure output. Native tests also check compressed replay.
The frozen corpus remains unchanged. C++ still skips 142 traces.

The encoders now compare raw and compressed body sizes. They preserve
raw on a tie. Short DEFLATE streams can vary by compressor, even at the
same level. General byte equivalence remains open. See [F31](https://yrashk.com/aufheben/findings.html#F31)
and [F33](https://yrashk.com/aufheben/findings.html#F33).

### Three required positive elements

At 062e94a the same eleven workers matched 420 generated cases and two
reduced witnesses across four reports. The [campaign log](properties/DIFFERENTIAL.md#three-required-elements)
lists seeds, input files and commands. All five hand-picked examples
for F31, F32 and F34 also matched across the eleven paths. Hegel's
`sum-required-triples` family samples h in [1, 6], length caps three
and four, and thresholds from 2h+1 through 3h. The frozen counts are
unchanged. Larger lists, signed element ranges, general pass scheduling
and arbitrary failure predicates remain open.

### C++ UUIDs

The native C++ checker matched 618 frozen traces, 21,018 callbacks and
198 failure replays with 121 traces skipped. It passed 684 generated UUID
programs and one reduced example, including [160 new cases](properties/reports/cpp-uuid.json)
with varied budgets. From properties run
`python recheck.py --family uuid reports/*uuid*.json --worker ../implementations/cpp/build/check`.

### C++ IP addresses and wide host offsets

C++ matched 633 frozen traces, 21,498 callbacks and 198 failure
replays. It skips 106 traces. All eleven worker paths matched the
[288 IP programs](properties/reports/cpp-ip.json) and [160 UUID programs](properties/reports/cpp-uuid.json).
The C++ [IP rerun](implementations/cpp/MAINTENANCE.md#ip-addresses) matched
1,428 generated inputs and one reduced regression including those 288.
The native tests passed under GCC 14.2.0 with undefined behavior
sanitization. Both C++ and the pinned Python oracle replayed explicit
compressed tapes for the largest 121-bit host offset and an IPv4 /32.
C++ address formatting uses POSIX networking functions. General format
shrinking and public integer types beyond 64 bits remain open.

### C++ binary choices

The checker matched 642 frozen traces, 21,786 callbacks and all 198
failure replays with 97 traces skipped. All eleven workers matched
[256 varied-budget inputs](properties/reports/cpp-bytes.json).
The [length boundary campaign](properties/DIFFERENTIAL.md#binary-length-boundaries)
covers base64 padding, the one-byte pool and lengths crossing 255.
The oracle and C++ tests separately replay Rust blobs for lengths 1 and 40.

### C++ Unicode scalar choices

The C++ checker matched 661 runs, 22,333 callbacks and 198 failure
replays. It skips 78 traces. The C++ history check matched 2,054 generated
programs and one reduced input across binary and text. All eleven workers
matched [280 fresh cases](properties/reports/cpp-text.json). C++ also
matched [256 character filter programs](properties/reports/cpp-characters.json).
The verifier counts code points and compares every observed interval,
including gaps around surrogate code points. Named Unicode categories
and arbitrary string shrinking are open. The native tests passed GCC
14.2.0 undefined behavior sanitization.

The [character filter campaign](properties/DIFFERENTIAL.md#character-filters)
matched all eleven worker paths on 512 generated programs. The 73rd
default family compares single-scalar values and exact interval metadata.
F# uses a one-scalar string here because its separate `Gen.char` API
returns a UTF-16 code unit. Category filters and equivalence of error
handling for invalid filters remain open.

The [74th family](properties/DIFFERENTIAL.md#largest-finite-floats)
exercises signed bounds near the largest finite binary32 and binary64
magnitudes. All eleven paths matched 576 fresh programs. C++ now matches
693 frozen runs, 23,357 calls and 198 failure replays with 46 runs
skipped. A separate native test replays a width-32 Rust failure blob.
The worker preserves binary64 NaN payloads via the observation API
([F36](https://yrashk.com/aufheben/findings.html#F36)).
Public float shrinking and complete coverage of signed bounds remain open.

The [75th family](properties/DIFFERENTIAL.md#signed-zero-bounds) covers
signed zero bounds on both widths. After the fixes in [F37](https://yrashk.com/aufheben/findings.html#F37)
and [F38](https://yrashk.com/aufheben/findings.html#F38),
eleven worker paths matched 400 generated signed-zero programs, two
reduced witnesses and 576 float controls. Racket also passed native
negative-zero singleton properties at both widths. This campaign covers
inclusive bounds. Exclusive endpoints and arbitrary float shrinking still
need portable campaigns.

The [76th family](properties/DIFFERENTIAL.md#repeated-populations)
covers equal values at distinct positions. All eleven workers passed
128 population programs, 24 dictionary programs and one reduced witness.
The C++ verifier now matches 715 frozen runs, 24,491 calls and 198
failure replays. Across 21 reports, C++ matched 4,351 generated programs
and one reduced case in the eight finite collection and filtering
families. The native tests passed undefined behavior sanitization.
The remaining 24 frozen cases involve composition and recursive trees.
General dictionary generators and arbitrary composed failures remain open.

C++ now matches 733 frozen runs, 25,069 callbacks and 198 replays.
The six remaining cases are recursive trees. The 77th default family
[tests repeated mixed records](properties/DIFFERENTIAL.md#mixed-records).
All eleven paths matched [96 mixed records](properties/reports/cpp-mixed-records.json)
and [336 composition controls](properties/reports/cpp-composition.json).

### C++ recursive draws and full frozen corpus

The C++20 verifier matched all 739 runs, 25,261 calls and 198 failure
replays. It now fails on unsupported fixture kinds. The native suite
also replays a minimized tree and both mixed float, binary and text
blobs. GCC 14.2 undefined behavior sanitization passed. C++ matched
5,664 generated inputs and one reduced witness across 31 reports for
composition and trees.

The [78th default family](properties/DIFFERENTIAL.md#recursive-limits)
tests shallow depth caps, tight leaf budgets and nonzero leaf intervals.
All eleven paths matched 192 tree programs and [936 fresh cases across
all 78 default families](properties/reports/cpp-78.json). The latter
used 12 varied-budget programs per family. The campaigns overlap with
the 31-report check. These results cover binary trees and the portable
program language. Shrinking recursive failures, other branch arities,
public frontend compatibility and broader engine behavior remain open.

### Native Java Boolean subset

[Java 21](implementations/java/README.md) matched 77 frozen runs and
2,433 callbacks. The other 662 traces and all 198 frozen failure replays
remain outside its scope. Two additional Rust Boolean failures replayed
through the Java API. Seven JUnit tests passed. The [79th default
family](properties/DIFFERENTIAL.md#half-probability-thresholds) targets
the unsigned threshold around 0.5. All twelve paths matched 384 fresh
programs across six Boolean families. Java also matched those families
in the versioned history, 2,621 cases including the fresh campaign.
See [F40](https://yrashk.com/aufheben/findings.html#F40) for
the distinction between replay and byte-identical compression.

### Java integer generation and replay

The native Java 21 verifier passed 261 frozen traces (8,118 calls) and
126 integer failure replays. It skips 478 traces. Across 32 versioned
reports Java matched 5,676 generated and nine reduced integer programs
including 128 [arbitrary-width cases](properties/reports/java-bigint.json).
The [first campaign](properties/reports/java-integers-before.json)
caught a [rounding error](https://yrashk.com/aufheben/findings.html#F41).
The [second](properties/reports/java-integers.json) matched on all 672 cases.
Across these two reports the twelve workers ran 1,120 programs and two
reduced witnesses. Four workers rejected bounds below the signed minimum
([F42](https://yrashk.com/aufheben/findings.html#F42)).
The other eight matched every case.
All twelve matched the [128 positive controls](properties/reports/upper-seam.json)
in the new 80th default family.

### Java integer lists and failure replay

Java now passes 322 complete frozen traces, 10,016 calls, all 198
failure blob replays and ten JUnit tests. The 417 skipped traces include
the original searches for those failures. Replaying a stored minimum
tests consumption of its choices and reproduction of the predicate.
Matching the original search still requires general shrinking.

Java matched 1,231 list programs across 19 historical reports, including
[192 fresh lists](properties/reports/java-lists.json). All twelve worker
paths matched these 192 and the [96 precision cases](properties/reports/java-list-precision.json)
in [family 81](properties/DIFFERENTIAL.md#list-precision). The two list
campaigns include varied budgets on both sides of the mutation threshold.
Nested and discarded span behavior remains open in Java.

### Native Java scalar shrinking

Java 21 now executes 459 frozen traces (15,485 callbacks), with 280
skipped and all 198 failure blobs replayed. Twelve JUnit tests passed,
including generated even thresholds, failure statistics, replay of the
shrunk example and a deliberately unstable failure. The worker records
rejection, health checks, exhaustion, five unreported replays, shrink
attempts and acceptance plus the final replay. Single integer choices
are supported even when a mapping changes the sign or offsets the output.
General failure identity, list shrinking and broader shapes remain open.

Java matched [480 fresh cases in 15 families](properties/reports/java-scalar.json)
and [160 mapped windows](properties/reports/java-mapped-window.json).
See [the commands](properties/DIFFERENTIAL.md#mapped-windows).

Java also matched 7,726 generated and 16 reduced programs from 34
versioned reports covering the 15 scalar families above. This count
includes the new 480-case scalar campaign.

### Mapped failure regressions

Across twelve workers, 640 programs first exposed 19 trace differences.
Eight mapped-zero failures each affected the native Python frontend and
Racket ([F43](https://yrashk.com/aufheben/findings.html#F43)).
Three more Racket cases lost filter suppression
([F44](https://yrashk.com/aufheben/findings.html#F44)).
After correction the same 640 inputs matched on all twelve paths.
Both Python paths and Racket passed all 739 frozen runs, including
25,261 callbacks and 198 replays in the Racket verifier. The Python
frontend passed 14 local tests and 108 selected upstream tests.
The harness now separates premature health checks from other trace
length differences during reduction.

### Java dependent draws

Java passed 522 frozen traces (17,381 calls), skipped 217 and passed
all 198 failure replays plus 13 JUnit tests. Twenty-four prior reports
provided 2,055 generated cases and three reduced witnesses, all matching.
All twelve workers matched [256 new dependent programs](properties/reports/java-dependent.json)
across four families. See [the Java commands](implementations/java/MAINTENANCE.md#dependent-draws).

### Java list shrinking

The native Java worker matched 586 frozen traces and 19,992 callbacks,
including the complete searches for all 198 replayed failures. It skipped
153 traces. Fifteen JUnit tests passed. The new tests cover generated
two-element minima, final replay and an interrupted list prefix.
The [forced stop regression](https://yrashk.com/aufheben/findings.html#F45)
came from treating a determined continuation flag as free to supply.

Java matched 2,907 generated cases and nine reduced witnesses from 30
earlier list-sum reports. All twelve paths matched [240 fresh list
programs](properties/reports/java-sums-fixed.json) plus [96 byte boundary
cases](properties/reports/java-sum-bytes.json). See the [family 83
commands](properties/DIFFERENTIAL.md#list-sum-byte-boundaries).
Evidence covers positive sum thresholds, variable lengths starting
at zero and nonnegative integers with lower bound zero. Fixed lengths,
signed elements and arbitrary nested failures need separate checks.

### Java filters and flat maps

Java now matches 594 frozen traces and 20,709 callbacks. It skips
145 traces and still replays all 198 failures. Seventeen JUnit tests
passed. The worker exercises the native filter and flatMap generators,
including incomplete draws with three attempts, suppressed health checks
and fixed lists of flags whose length comes from a preceding integer.

Java matched 1,937 cases across 19 versioned reports, including the
[144 fresh programs](properties/reports/java-filter.json). All twelve
worker paths matched those and [64 additional filter boundary
programs](properties/reports/java-filter-boundaries.json). The new
[84th family](properties/DIFFERENTIAL.md#filter-boundaries) checks that
the rejected attempts appear in choice nodes and stay out of completed
draws. Failure shrinking inside these composed generators remains open.

### Java composite generators

Java matched 622 complete traces and 21,575 calls, replayed all 198
failures and skipped 117 traces. Nineteen JUnit tests passed. Spans
retain their opening order, and standalone primitive choices have their
own mutation groups. Java matched 4,178 generated and one reduced case
from 23 earlier reports and 992 cases from the Java filters, list,
sum and dependent campaigns after the mutation change.

All twelve paths matched [320 composite cases](properties/reports/java-composite.json)
and [96 nested lists](properties/reports/java-nested-limits.json).
[Family 85](properties/DIFFERENTIAL.md#nested-limits) checks that a
shared generator label does not override the receiving list's bounds.
Coverage includes repeated branches and variable-length records.
General shrinking of nested failures remains open.

### Java finite collections and map semantics

Native Java passed 637 complete traces (22,058 callbacks), 198 failure
replays and 21 JUnit tests. The remaining 102 frozen traces cover binary,
text, floating point, IP addresses, UUIDs and recursive trees. Java matched
3,439 generated and two reduced cases across 23 reports, including the
[set encoding control](https://yrashk.com/aufheben/findings.html#F46).
All twelve native worker paths matched [336 fresh finite collections](properties/reports/java-collections.json)
and [96 dictionary capacity programs](properties/reports/java-dict-capacity.json).

The [original Java baseline](baselines/reports/java.json) checks callback
values, verdicts and status. It matched 634 of 637 runs and all 198
replays. Its three map differences are preserved in the report.
[The separate public API comparison](implementations/java/compare_maps.py)
matched the original Java maps on 145 cases. Portable dictionary equality
uses a separate adapter, as described in [F47](https://yrashk.com/aufheben/findings.html#F47).

### Recursive tree generation in Java

Native Java passed 643 of 739 frozen runs (22,250 callbacks), all 198
failure replays and 29 JUnit tests. The 96 unimplemented inputs cover
binary, text, floating point, IP addresses and UUIDs. Java matched
1,486 historical recursive inputs and [240 fresh programs](properties/DIFFERENTIAL.md#recursive-tree-capacity)
using Python's retry policy. General recursive shrinking remains open.

With its default public policy, Java matched the original Java binding
on 241 tree cases and 145 map cases. The original Rust and Java workers
agreed on all 240 generated tree programs. Each differs from the Python
oracle on three frozen tree runs. [F48](https://yrashk.com/aufheben/findings.html#F48)
isolates a retry after the core has discarded a completed tree.

### Java UUID and address generation

The [Java worker](implementations/java/README.md) matched 679 of 739 frozen
runs (23,402 callbacks), all 198 stored failure replays and 43 JUnit cases.
The remaining 60 skips cover text, binary and floating point. It matched
3,586 historical inputs and five reduced witnesses from 18 reports, then
[256 fresh inputs](properties/DIFFERENTIAL.md#mixed-address-choices).
Tests also replay IPv4 and IPv6 endpoint failures through the public API.

The [original Java binding](baselines/reports/java.json) matched all 27
applicable new runs. It lacks selectors for nil UUIDs and IPv4 networks.
Those nine portable programs are checked separately in native Java.

### Java binary arrays

Java matched 688 of 739 frozen runs (23,690 callbacks), all 198 stored
failure replays and 49 JUnit cases. The 51 remaining skips cover text
and floating point. Byte generation matched 1,081 prior inputs from
20 reports and [192 fresh programs](properties/DIFFERENTIAL.md#binary-length-distribution).
Two additional Rust failures exercise raw and compressed byte replay.
Byte minimization remains unverified. The [original Java binding](baselines/reports/java.json)
matched all nine binary runs and retains the six earlier differences
on map sampling and recursive retries.

### Java Unicode strings

Native Java passed 707 of 739 frozen runs (24,237 callbacks), 198 stored
failure replays and 54 JUnit cases. The remaining 32 frozen runs cover
floating point. Java matched 3,889 historical inputs and one reduced
case from 27 reports, plus [336 fresh inputs](properties/DIFFERENTIAL.md#alphabet-order).
Two separate Rust failure tapes exercise raw and compressed string replay.
Unicode category parity and string shrinking remain open.

The [Java baseline](baselines/reports/java.json) matched 16 of 19 text
runs. All three differences reproduce the empty alphabet behavior
documented for TypeScript in [F04](https://yrashk.com/aufheben/findings.html#F04).

### Java floating point and frozen corpus milestone

Native Java 21.0.13 matched all 739 frozen runs, 25,261 callbacks and
198 stored failure replays. Its verifier now fails on skipped inputs.
All 61 JUnit cases passed. Java matched 5,206 historical float programs
and four reduced examples from 25 reports. After correcting the nested
integer encoding in [F51](https://yrashk.com/aufheben/findings.html#F51),
all five new reduced witnesses and [512 new inputs](properties/DIFFERENTIAL.md#normal-and-subnormal-boundary)
matched. The [original Java binding](baselines/reports/java.json) matched
720 of 730 applicable runs and 198 replays. A typed NaN difference is
isolated in [F50](https://yrashk.com/aufheben/findings.html#F50).
The frozen corpus leaves general shrinking, stateful generation, database
behavior, richer settings, multiple failures and target search open.

### Mixed primitive tuples in Racket and Java

[128 generated programs](properties/reports/mixed-campaign.json) matched
on both workers, including 32 raw and 96 compressed failure tapes.
Generation, reconstructed final nodes, uncompressed bytes and reverse
replay through libhegel 0.53.8 all agreed. Both workers rejected shortened,
extended and reversed programs. [F52](https://yrashk.com/aufheben/findings.html#F52)
records a corrected float distribution error. Racket passed the frozen
suite and the self-hosted mixed checks. Java passed 62 JUnit cases and
all 739 frozen runs. See the [reproduction commands](properties/README.md#mixed-primitive-replay).
These single-case mixed comparisons leave mutation across repeated
float fields and general tuple minimization open.

### Mixed replay in native Python and unbounded floats

Both native Python workers passed the 128 bounded mixed programs and
739 frozen runs with site packages disabled. Both Python workers,
Racket and Java also passed [256 generated programs and four controls](properties/reports/mixed-unbounded.json),
including 82 raw and 178 compressed tapes. The live check verified
reverse replay using the original Python binding with libhegel 0.53.8.
[The seed-84 control](https://yrashk.com/aufheben/findings.html#F53)
caught a Java tuple serialization error missed by the two canonical NaNs
in the fresh sample. These comparisons cover single generated cases,
with shrinking disabled. They do not establish general failure reduction.

### Repeated mixed fields and .NET replay

Native C# and F# each passed the 128 bounded and 260 unbounded mixed
programs offline and live. Both also matched 739 frozen runs, 25,261
callbacks and 198 failure replays each. The two .NET workers, both
native Python workers, Racket and Java passed [129 repeated-field and
control cases](properties/reports/mixed-repeated.json), 53 raw and 76
compressed. Each worker regenerated the draws, replayed the Rust tape,
re-encoded consumed choices for Rust replay and rejected three altered
programs. These runs exercise single cases without shrinking.
[F54 and F55](https://yrashk.com/aufheben/findings.html#F54)
document two native F# fixes. Recheck the additional integer evidence
from properties with

```sh
python recheck.py reports/fsharp-wide.json \
  --worker 'dotnet ../implementations/csharp/Check/bin/Release/net8.0/Check.dll' \
  --worker 'dotnet ../implementations/fsharp/Check/bin/Release/net8.0/Check.dll' \
  --worker 'racket ../implementations/racket/worker.rkt'
```

### Mixed replay in TypeScript and Ruby

Node 24.22.3 and Ruby 3.4.6 each passed 739 frozen runs, 25,261 calls
and 198 replays. Their workers passed 517 mixed cases offline and live
across the bounded, unbounded and repeated-field campaigns. The Ruby
worker exercises the native engine shared by both API packages. Their
public tests run separately.

The [signed integer campaign](properties/reports/mixed-seams.json)
adds 160 programs, 10 raw and 150 compressed. TypeScript, Ruby, C#, F#,
Java, Racket and both Python workers matched live generation, final
replay events and decompressed choices. Rust accepted all eight workers'
re-encoded tapes. [Reproduction commands](properties/README.md#signed-integer-boundaries-in-mixed-tuples)
include the seed. A separate 60-case check validates minimal signed
width, byte order and JSON tagging against the reference. These tuple
campaigns still disable failure minimization.

### Go arbitrary integers and mixed replay

Go 1.26.12 with cgo disabled matched 739 frozen runs, 25,261 calls and
198 replays. Go passed 677 prior mixed cases and the [combined campaign](properties/reports/mixed-combined.json)
live and offline. All nine workers listed in the [reproduction instructions](properties/README.md#combined-mixed-choices)
passed 101 combined cases, 11 raw and 90 compressed, including reverse
replay through libhegel 0.53.8. Two alternate envelopes and three
incompatible programs exercise the first tape of each campaign.

Go, Racket and native Python matched [512 varied-budget integer programs](properties/reports/go-bigint.json)
without differences. Generate those inputs from properties with

```sh
python differential.py --seed 3348759069789921690 --family bigint --family integer-seam --cases 256 --vary-budget --out /tmp/go-bigint.json --worker /tmp/go-worker
```

These tests cover generation and tape fidelity. Arbitrary-precision
failure minimization and mixed mutation across many callbacks remain open.

### Julia mixed replay and changed constraints

Julia 1.11.9 matched 739 frozen runs, 25,261 calls and 198 replays.
Its native suite includes 29 mixed replay assertions and 700 generated
range checks. The Julia worker passed 778 mixed cases live, including
reverse Rust replay. Julia, Go and Racket matched [256 further integer
programs](properties/reports/julia-bigint.json). Generate them from
properties with

```sh
python differential.py --seed 12580845545968759718 --family bigint --family integer-seam --cases 128 --vary-budget --out /tmp/julia-bigint.json --worker julia --project=../implementations/julia ../implementations/julia/worker.jl
```

The [constraint campaign](properties/README.md#replay-after-a-constraint-changes)
tested Julia, Go, TypeScript, Ruby, C#, F#, both Python workers, Racket
and Java live and offline. Each replayed 16 original tuples, accepted
64 compatible edits with revised node constraints and rejected 64
disjoint edits. This checks replay validity independently of generation
under the original bounds. Exception messages, overlapping domains that
exclude only some choices and shrinking under changing constraints
remain outside this campaign.

### Native C++ mixed replay and overlapping ranges

GCC 14.2 with GMP 6.3.0 and zlib passed 739 frozen runs, 25,261
callbacks and 198 failure replays. C++ passed 778 mixed cases and
the original 128 constraint edits. Go, Racket and C++ agreed with
Rust on [256 fresh integer programs](properties/reports/cpp-bigint.json).
Generate the inputs from properties with

```sh
python differential.py --seed 9307704997758143266 --family bigint --family integer-seam --cases 128 --vary-budget --out /tmp/cpp-bigint.json --worker ../implementations/cpp/build/check
```

The [overlap campaign](properties/README.md#partially-overlapping-bounds)
adds C++ to the previous ten workers. Each reproduced 48 original
tuples, accepted 134 edits preserving the recorded choices and rejected
134 edits excluding them. This extends changed constraints to partially
overlapping integer and size ranges. Floating-point overlap, dependent
ranges, mutation and general mixed shrinking remain open.

### Nim mixed replay and signed zero

Nim 2.2.4 with pure Nim bigints 1.1.0 passed 739 frozen runs,
25,261 callbacks and 198 replays. The worker passed all 778 mixed
cases live and offline and 396 prior constraint edits offline. Nim,
Go and Racket matched [256 fresh integer programs](properties/reports/nim-bigint.json).
Generate them from properties with

```sh
python differential.py --seed 16996690373188190789 --family bigint --family integer-seam --cases 128 --vary-budget --out /tmp/nim-bigint.json --worker ../implementations/nim/build/worker
```

The [float split campaign](properties/README.md#float-replay-at-signed-zero)
tested all twelve native worker paths, including both Python paths.
Each matched the 68 original tapes, accepted 68 compatible edits and
rejected 68 incompatible edits live and offline. Both zero signs were
forced at each float width. Replaying across changes in width, general
mixed shrinking and arbitrary-precision reduction remain open.

### Cross-width replay of unbounded floats

All twelve workers matched the [width campaign](properties/README.md#changing-float-width-on-replay)
live and offline. Each replayed 110 original programs and 206 width
changes, one float at a time. The table counts edits per worker.

| Direction | Callback bits changed | Callback bits identical | Rejected |
| --- | ---: | ---: | ---: |
| 32 to 64 | 73 | 30 | 0 |
| 64 to 32 | 72 | 13 | 18 |

All 188 accepted edits preserved the binary tape payload. The
recorder independently calculated the projected values, including
[F56](https://yrashk.com/aufheben/findings.html#F56).
The negative control rejects a worker that updates constraints but
returns stale callback bits. These cases leave bounded width changes
and mixed failure minimization open.

### Independent Rust and mixed machine integers

[Native Rust](implementations/rust/README.md) on rustc 1.100.1 passed seven
tests, 261 generation traces (8,118 calls) and 134 final failure replays.
344 frozen runs were skipped. Shrinking and failure discovery traces remain
open. The [scalar campaign](properties/reports/rust-scalars.json) matched
1,248 varied-budget programs across 13 families. A deliberate perturbation
diverged on 13 of 16 integer programs. Rechecking 2,054 historical inputs
and two reductions found [a tail rounding issue](https://yrashk.com/aufheben/findings.html#F57)
that the fresh campaign missed. All matched after correction.

The [integer tape campaign](properties/reports/mixed-integer-tapes.json)
passed 96 programs (28 raw and 68 compressed) on 13 workers covering
Rust, Nim, C++, Julia, Go, TypeScript, Ruby, C#, F#, both native Python
adapters, Racket and Java. See [procedure](properties/README.md#mixed-machine-integer-tapes).

### Rust single-integer shrinking and shifted failure windows

[Native Rust](implementations/rust/README.md) now checks **398 complete
runs, 13,587 calls and 134 additional blob replays** on rustc 1.100.1.
This supersedes the replay-only scope above. 341 frozen runs remain
unsupported. Ten native tests include an exact attempt schedule, changed
draw count and filter limits. Scalar failures with affine mapping, rejection
and bounded failure predicates now run the callback throughout shrinking.

Rust matched [896 threshold and window programs](properties/reports/rust-shrink.json),
[128 rejection and exhaustion programs](properties/reports/rust-filter.json)
and 1,736 historical inputs plus eight reductions. The additional
[shifted-window campaign](properties/reports/shifted-window.json) matched
Rust, Racket, Go, native Python and Java on 160 varied-budget inputs.
The reference found 146 failures with 552 accepted improvements. All
reached the closest failing integer to zero. The [semantic test and commands](properties/README.md#shifted-integer-failure-windows)
check this independently of worker agreement. General multi-choice reduction
and distinguishing separate panic causes are still open.

### Fixed-size pair sums and mutation

[Procedure](properties/README.md#fixed-pair-sum) and [findings F58–F60](https://yrashk.com/aufheben/findings.html#F58).
Native Rust and Racket matched the original 128 inputs, three reductions,
the 256-input rerun and 256 inputs with a separate seed. Counts overlap.
Both standalone verifiers checked 9,590 callbacks and 226 blob replays
across the independent 256 inputs and the three reductions. Both ports
have self-hosted minimum checks. Rust supports fixed-size vectors and
pair mutation. Reduction evidence covers two equally bounded integers
starting at zero and a positive sum threshold. Native Go and Python
still need fixed-list tape handling during shrinking. No claim here
covers arbitrary lengths or heterogeneous choice constraints.

### Fixed pair replay and byte boundaries

[F60](https://yrashk.com/aufheben/findings.html#F60) is fixed
in the Go portable reducer and both Python paths. The five workers including
Rust and Racket matched 640 historical entries and three reductions (with
overlap), then 128 fresh byte-boundary cases. The [replay checks](properties/README.md#fixed-pair-replay)
covered 47 failures with 141 positive and 141 negative cases per worker.
[F61](https://yrashk.com/aufheben/findings.html#F61)
corrects the earlier assumption that a replay must use every valid choice.

### Replaying failures before the last choice

[F61](https://yrashk.com/aufheben/findings.html#F61)
is fixed for all 13 tuple workers. Each matched generation, full replay
and 320 shorter callbacks on 64 new integer tapes (21 raw, 43 compressed).
Each of the 12 mixed-type workers also matched 490 shorter callbacks
across 53 programs (10 raw, 43 compressed). The latter include five
controls. [Commands and reports](properties/README.md#replay-every-tuple-prefix).
All 13 still rejected the noncanonical raw examples in F62 and F63
accepted by libhegel 0.53.8. These are outside the tested canonical
encoder output.

### V1 decoder compatibility

[F62–F64](https://yrashk.com/aufheben/findings.html#F62)
are fixed on the 13 paths above. The [decoder battery](properties/README.md#v1-decoder-boundaries)
matched all 648 cases per worker, including 640 accepted tapes, eight
rejections and exact canonical re-encoding. The 64 integer programs
and 53 mixed programs also passed with an edited Boolean byte, extra
data inside the compressed payload and an extra zlib stream. The original
replay and prefix checks ran alongside the edits. The later checks below extend this to integer records.

### Historical integer replay

[F65 and F66](https://yrashk.com/aufheben/findings.html#F65)
are fixed in the same 13 workers. Each matched all 426 [integer decoder cases](properties/README.md#historical-integer-records),
including fixed-width signed and unsigned 128-bit endpoints, redundant
sign extension, empty zero, truncation and invalid tags. The 396 successful
replays per worker also matched the canonical payload and the following
Boolean. The original provides the replayed draws. The harness checks the
expected choice metadata separately because original replay omits it.
Native Rust now supports arbitrary-width integer replay in scalar tuple
fields. Its random generation and shrinking limits are unchanged.

A second live run with `--seed 1408273620712 --cases 96` matched 554
cases per worker, including the repeated boundary controls. The 648
Boolean decoder cases and 64 prefix integer programs also passed on
all 13 workers after the [zero writer correction](https://yrashk.com/aufheben/findings.html#F67).

### OCaml scalar subset and signed 63-bit boundaries

[Native OCaml](implementations/ocaml/README.md) passed 264 complete runs
(8,679 callbacks), 134 additional final failure replays and 256 self-hosted
round trips. It skipped 475 complete histories, including the 134 replayed
failures. Shrinking, lists and PPX integration remain outside this scope.
The new worker matched all 648 Boolean and 426 integer decoder cases and
64 prefix integer programs. Its seeded negative control detected 13 of
16 runs with the deliberate perturbation.

After [F68](https://yrashk.com/aufheben/findings.html#F68),
the worker matched 5,062 generated report entries and three reductions
with overlap. This includes [1,440 fresh cases](properties/reports/ocaml-scalars.json)
over 15 families. The [signed 63-bit campaign](properties/reports/integer-int63.json)
matched 128 additional inputs on all 14 workers, including both Python
paths. These are portable worker tests. The original binding's narrower
public seed and integer limits still apply.

### Shifted divisibility and OCaml shrinking

[Native OCaml](implementations/ocaml/MAINTENANCE.md#scalar-shrinking) now matches
398 complete fixture runs (13,587 callbacks), 134 explicit replays and
skips 341 histories. All 134 replays also passed as complete histories.
The scalar reducer matched 3,992 generated entries and eight reductions,
including [1,200 new inputs](properties/reports/ocaml-shrink.json)
over 15 families. Counts overlap earlier reports.

[F69](https://yrashk.com/aufheben/findings.html#F69)
exposed 19 disagreements per worker on the [new family](properties/README.md#shifted-divisibility)
before the fixes. OCaml, Racket, Rust and both Python workers matched
1,584 generated entries and one reduction each. This combines the 1,200
inputs above, the [128 original programs](properties/reports/ocaml-shifted-divisible.json)
and [256 more programs](properties/reports/ocaml-shifted-divisible-second.json).
The subsequent fixes cover all 14 native paths. Each matched the
480 generated inputs and three reduced witnesses across the two shifted
reports above and [96 fresh inputs](properties/reports/shifted-divisible-verified.json).
This includes [F70](https://yrashk.com/aufheben/findings.html#F70).
The unmodified [Rust and Python bindings](baselines/README.md#shifted-failure-windows)
matched on 25,896 callbacks and 425 additional replays. The native
scheduler changes apply to one integer choice. Multi-choice mutation,
branch switches and random continuation still require separate checks.

### OCaml fixed pairs

The OCaml worker matched 768 earlier pair inputs and three reductions.
It also matched 448 new inputs alongside Rust, Racket, Go and both Python
workers. These cover [small and byte-sized pairs](properties/reports/ocaml-pairs.json),
[additional small bounds](properties/reports/ocaml-pairs-small.json) and
[wide pairs](properties/README.md#wide-fixed-pairs). On the 14 wide-pair
failures each worker matched 42 positive replay variants and rejected
42 negative controls. OCaml also matched 141 positive and 141 negative
replays for the historical byte-boundary program set. The 398 complete
standalone fixture histories and 134 explicit replays still pass.

The [original binding comparison](baselines/reports/pairs.json) covered
the same 448 inputs on unmodified Rust and 319 on OCaml. The other 129
seeds exceed OCaml's signed machine range. Both replayed all 252 failures.

### Original OCaml element grouping

[F06](https://yrashk.com/aufheben/findings.html#F06) now
has an isolated grouping control. Adding a composite span in the original
OCaml test program brought 65/94 histories to 94/94 and 56/93 [new
histories](properties/reports/ocaml-span-sums.json) to 93/93. Rust and
Python agreed throughout. An identity map made no change. Ordinary OCaml
baseline counts still report the original 29 differences.

### Native OCaml variable lists

[Native OCaml](implementations/ocaml/MAINTENANCE.md#variable-length-lists)
matched 523 complete runs with 18,096 callbacks and 198 failure replays.
216 runs remain outside its verifier. The [480 new cases](properties/reports/ocaml-lists.json)
matched OCaml, Racket, both Python paths, Go, Nim, Julia, Ruby, C++, Java,
C#, F# and TypeScript. Native Rust subsequently passed this campaign too.
Coverage includes forced continuation flags, mutation, interrupted
attempts and nonnegative sum failures with one-element minima.

The [original comparison](properties/README.md#list-element-spans) matched
94 fixture and 93 generated callback histories in each span convention.
Three generated seeds exceed the original OCaml machine range. The
portable worker also matched all 96 generated histories with full seeds.

### Native Rust bounded vectors

[Native Rust](implementations/rust/README.md) passed 523 complete fixture
runs, 18,096 callbacks and 198 explicit replays. It still skips 216 runs.
It matched 1,440 historical list and pair inputs and three reductions.
All 14 native worker paths matched [288 fresh inputs](properties/reports/rust-lists.json)
covering repeated mutation candidates and single-element sum minima.
The [negative control](properties/README.md#duplicate-vector-mutations)
caught all eight deliberately missing forced flags.

### Coordinated list reductions in native Rust and OCaml

Both ports matched 1,796 earlier variable-list sum inputs, eight reductions
and 864 list generation and single-element threshold inputs. The correction
in [F71](https://yrashk.com/aufheben/findings.html#F71)
covers partial transfers, joint reductions, prefixes and neighbor increases.
Both ports still pass 523 complete fixture runs and 198 explicit replays.

All 14 native worker paths matched the [352 fresh cases](properties/README.md#multi-element-sums).
Original Rust matched all 352 callback histories, and original OCaml matched
225 using grouped elements. Both matched all 136 replays in the
[separate baseline](baselines/reports/multi.json). This covers specific
nonnegative sum predicates with two through four required elements.
More general predicates and arbitrary nested span layouts remain open.

### Lists with one or two required elements

Racket, Rust, OCaml and both Python workers matched 784 generated cases
and three reductions in the [required-element campaigns](properties/README.md#required-list-elements).
They also matched 736 earlier inputs across four list reports.
The [original baseline](baselines/reports/minimum.json) used grouped
OCaml elements and the original Rust frontend. [F72](https://yrashk.com/aufheben/findings.html#F72)
and [F73](https://yrashk.com/aufheben/findings.html#F73)
cover the forced flags and the order of replacement attempts.

The other nine workers initially differed on all 16 inputs and one
reduction in the first report. Go, Julia and Nim lost the forced flag.
C++, Java and TypeScript declined the programs. Ruby, C# and F# diverged
during confirmation. After the fixes all nine matched the same 784 cases
and three reductions. This brings both required-element families to all
14 worker paths. These counts refer to the portable runners. The public
APIs have separate limits described in each port's README.

Minimum sizes above two, combined minimum and high-threshold constraints,
and general nested lists remain open.

### Bounded random continuations during list shrinking

All 14 native worker paths matched [352 generated inputs and one
reduction](properties/README.md#list-extension-budget) after correcting
[F74](https://yrashk.com/aufheben/findings.html#F74).
The new checks reach the sixteenth extra choice with both a forced stop
and an unforced continuation. Original Rust matched 353 histories and
grouped OCaml matched 98. Both matched 345 [failure replays](baselines/reports/continuation.json).
The tested shape is one variable-length list of integers in 0…1 with
minimum size one or two. A general probe budget must count choices across
nested generators. The eight-element limit here follows from this shape's
two choices per extra element and does not generalize to arbitrary draws.

### Native Clojure and signed 32-bit windows

[Native Clojure](implementations/clojure/README.md) on Clojure 1.12.6 and
OpenJDK 21.0.13 matches 398 scalar fixture runs, 13,587 callbacks and
134 independent blob replays. It skips 341 programs. Tested behavior includes
exact choice constraints, probability endpoints, wide integers, rejection,
health checks, exhaustion, affine windows, integer shrinking and final replay.
Mixed scalar replay passed 64 tapes. The [fresh scalar campaign](properties/reports/clojure-scalars.json)
covers 832 programs across 13 families. The combined replay of fresh and
historical campaigns includes 5,456 generated and one reduced input.
See [F76](https://yrashk.com/aufheben/findings.html#F76)
for a fixed search-order error. General shrinking, collections, floats,
text, stateful tests and full frontend compatibility remain open.

The new [signed boundary campaign](properties/reports/clojure-int32.json)
matched all 160 inputs across 15 worker paths including Clojure, Racket,
Rust, OCaml, Java, Go, Nim, Julia, C++, TypeScript, Ruby, C#, F# and both
Python paths. The [unmodified originals](baselines/reports/int32.json)
were checked separately against callback projections, including the F76 case.

### Clojure fixed vectors and cross-port gaps

Clojure now verifies 400 fixture runs, 13,620 callbacks and 134 replays.
339 runs are skipped. The [pair tests](implementations/clojure/MAINTENANCE.md#fixed-vectors-and-pair-shrinking)
matched 1,216 historical programs and three reductions, then 384 fresh
cases. Standalone replay covered 42 positive and 42 negative variants.
The 96 fixed-vector generation cases matched all 15 native worker paths.
For the other 288 programs only Clojure, OCaml, Rust, Racket, Go and both
Python paths matched all searches and shrinks. The first full recheck
reported 864 unsupported requests and 595 differences in five workers.
See [F77](https://yrashk.com/aufheben/findings.html#F77)
and the [originals](baselines/reports/vectors.json). No variable-size
Clojure vectors or general multi-choice shrinkers are claimed here.

### Fixed pairs in Julia, Nim and Ruby

[Rechecks](properties/README.md#fixed-pair-worker-rechecks) eliminated
the 119 failing-pair differences per port from the vector campaign.
Ruby now recognizes a fixed pair before checking the alternating tape
shape. Julia and Nim emit two integer choices when shrinking a pair.
All three verified 739 fixture runs, 25,261 callbacks and 198 replays
each. Native tests checked 16 seeds for sum ≥ 12. Julia and Nim exercise
their portable program interpreters here. General callback shrinking
remains open. Both Ruby API suites passed.

### Closing the fixed-pair gaps

The [vector campaign](properties/reports/clojure-vectors.json) exercises
copy mutation and pair sums around small, byte and binary64 boundaries.
C# and F# now route two integer choices through confirmation and reduction.
Java, C++ and TypeScript now accept these sum predicates. The C++ adapter
also encodes the final consumed choices directly, as documented in
[F78](https://yrashk.com/aufheben/findings.html#F78).

All 15 worker paths matched all 384 programs on the final rerun.
Each of these five ports matched 1,600 generated cases and three reductions
including the Clojure campaign and overlapping historical pair reports.
Each passed the standalone fixture checks for 739 runs, 25,261 callbacks
and 198 replays. Native tests included 130 TypeScript tests and 62 Java
tests. C++ and both .NET paths used their native test executables.
The [mixed report replay](properties/README.md#fixed-pair-worker-rechecks)
tested 119 failures with 357 reproductions and 357 negative controls per
worker across 15 paths. This covers one fixed pair of equally bounded
integers from 0…hi, with a positive sum threshold. Higher arities,
heterogeneous generators and arbitrary predicates need separate evidence.

### Elixir scalar engine and 60-bit integer windows

[Native Elixir](implementations/elixir/README.md) on Elixir 1.19.7 and
OTP 28 matched 398 scalar runs, 13,587 callbacks and 134 independent
blob replays. 341 runs remain unsupported. Four native tests and 26
selected upstream tests passed. Historical comparison matched 5,456
programs and one reduction. [Fresh differential coverage](properties/reports/elixir-scalars.json)
adds 1,344 inputs covering 14 families. All 16 worker paths agreed on
96 new integer windows. [F79](https://yrashk.com/aufheben/findings.html#F79)
compares the four original binding paths. Elixir public replay preserves
the additional reporting callback. General shrinking, collection mutation,
non-scalar generation, settings and full API compatibility remain open.

### Erlang scalar engine and signed byte windows

[Native Erlang](implementations/erlang/README.md) on OTP 28 matched
398 scalar runs, 13,587 callbacks and 134 separate replays. It skipped
341 runs. Six unchanged upstream tests and five local tests passed.
Historical comparison matched 6,992 generated programs and one reduction.
The [fresh campaign](properties/reports/erlang-scalars.json) matched 1,440
programs across 15 families. All 17 worker paths matched the same 192
[signed byte windows](properties/reports/byte-window.json).
[F80](https://yrashk.com/aufheben/findings.html#F80)
records the original binding comparison. Multi-choice shrinking, mutation,
non-scalar parity, broader settings and Antithesis integration remain open.

### Haskell scalar engine and individual shrink probes

[Native Haskell](implementations/haskell/README.md) on GHC 9.12.2
matched 398 runs, 13,587 callbacks and 134 independent replays. It
skipped 341 runs. All three original BasicProperties examples and
seven local tests passed. The [unmodified baseline](baselines/reports/bounded.json)
keeps its own 0.48.0 dependency. Both originals replayed 139 failures.
The native engine targets the 0.53.8 oracle and has a separate versioned
replay envelope. Its [fresh 16-family campaign](properties/reports/haskell-scalars.json)
matched 1,536 programs. [F81–F85](https://yrashk.com/aufheben/findings.html#F81)
cover scalar probes, serialization and tail rounding. General multi-draw
search, precise origin tracking, settings, stateful and concurrent
properties and full Zizek API parity remain open.

All 18 native worker paths matched [576 generated programs and two
reductions](properties/README.md#scalar-probe-regressions) for the bounded
integer and shifted divisibility families after the individual probe fix.
The original Haskell and Rust adapters expose callback values and verdicts.
The portable oracle supplies the finer-grained acceptance observations.

### Odin scalar engine and signed integer tails

[Native Odin](implementations/odin/README.md) matched 398 runs, 13,587
callbacks and 134 explicit replays with 341 unsupported runs. All 28
selected upstream tests and five local tests passed. The historical
recheck matched 10,448 generated cases and six reductions, including
the [F86 conversion witness](https://yrashk.com/aufheben/findings.html#F86).
The [fresh campaign](properties/reports/odin-scalars.json) matched 1,536
programs in 16 families. The separate original baseline still uses
0.43.7. Its suppressed empty runs are covered in [F12](https://yrashk.com/aufheben/findings.html#F12).

The new [signed-wide-tail](properties/README.md#wide-integer-tails)
family exposed a range guard in OCaml. All 96 programs now match on
Odin and eight peers. The bounded and divisibility subset matched on
all 19 worker paths. Counts include both Python paths. Wide coverage
here concerns generation. General shrinking, arbitrary precision,
collections, stateful tests, settings and API parity remain open.

### Swift generators and mapped integer mutation

[Swift 6.4.2](implementations/swift/README.md) runs two separately
importable Hegel packages over a native Swift engine. The standalone
verifiers run all supported fixture programs and explicitly replay the
134 failures in each subset.

| Path | Fixture runs | Callbacks | Skips | Fresh programs | Tests |
|---|---:|---:|---:|---:|---:|
| Native engine | 399 | 13,619 | 340 | 1,632 | 7 |
| Nassersala Gen | 394 | 13,572 | 345 | 1,440 | 6 |
| Semantical Generator | 399 | 13,619 | 340 | 1,632 | 9 |

The frontend workers select each library's generator API. Public runner
checks include five original Nassersala and six original Semantical tests.
The two paths matched 4,320 historical programs and two reductions.
All three Swift paths detected nine deliberately corrupted cases each.
Nassersala is limited to signed 64-bit public draws. Semantical supports
integer endpoints within Int128. Async and macro support, rich issue
reporting, full original tests and APIs, general shrinking, arbitrary
precision, floats, text, collections and stateful behavior remain open.

[Mapped tuples](properties/README.md#mapped-tuple-mutation) extend the
Odin verifier to 399 runs, 13,619 callbacks and 134 replays. All 34 Odin
tests passed. [F88 and F89](https://yrashk.com/aufheben/findings.html#F88)
separate a worker mapping error from engine mutation behavior.

## Lean, mutation and independent replay

| Surface | Verified against 0.53.8 | Open scope |
|---|---|---|
| [Lean](implementations/lean/README.md) | 399 frozen runs, 13,619 calls, 134 replays. [18 families](properties/reports/lean-scalars.json) at seed 4098742992934103917, 96 varied budgets each | 340 unsupported frozen cases, general shrink passes, richer generators and full settings |
| Signed 128-bit transitions and scalar replay | Lean, Racket, both Python paths, Haskell, Erlang, Elixir and Clojure matched 608 programs and 334 independent failure replays each | Other numeric domains and original engine version differences in F90 |
| Count-dependent draws | Lean, Racket, both Python paths, Odin, shared Swift and both Swift APIs matched 512 generated and one reduced case | Heterogeneous mutations and shrinking variable shapes |
| Bounded integers, shifted divisibility and affine windows | 23 paths matched 288 generated runs, 209 independent replays and 209 changed predicates each after F94 | Rejection reasons, malformed input and richer predicates |

See [the regression notes](https://yrashk.com/aufheben/findings.html) and [commands](properties/README.md).
Worker paths include multiple APIs and shared engines. Passing these
campaigns does not imply full API or trace conformance.

## Scalar replay decoding

All 23 paths in the preceding replay check passed both
[scalar tape campaigns](properties/README.md#scalar-tape-compatibility)
on the 0.53.8 target. Each row includes the same fixed zero probe.

| Seed | Generated programs | Reproducing requests per path | Rejected requests per path | Differences |
|---|---:|---:|---:|---:|
| 328826904109 | 32 | 962 | 560 | 0 |
| 774839871267490 | 64 | 1,706 | 1,080 | 0 |

The earlier 288 generation histories, 209 positive replays and 209 changed
predicates per path also passed after the decoder changes. F95 covers
nested integer records through the reference depth limit. Clone generation,
callback execution, arbitrary child types and clone shrinking remain open.
F96 covers the worker's ability to recover after rejecting invalid input.

## Cloned streams and 115-family gate

Racket and the two native Python worker paths matched the same
[3,680 fresh programs](properties/reports/racket-115.json), 32 per family
with varied budgets at seed 64879898310581213. Both clone families select
the generate phase only. The other ports have yet to implement these
generation schedules. See [commands](properties/README.md#cloned-choice-streams)
and findings F97–F99.

| Check | Per path | Scope still open |
|---|---|---|
| [Original inputs](properties/reports/clone-before.json) and [fresh clone schedules](properties/reports/clone-streams.json) | 576 generated, 3 reduced, 235 independent failure replays | Shrinking nested choices, richer child generators |
| Replay edits | 162 reordered schedules, 235 exhausted and 235 incompatible draws | Race-dependent behavior, arbitrary sibling edits |
| [Supplemental frozen traces](properties/fixtures/clone-streams.json) | 9 runs, 64 callbacks, 7 replays in Racket and the native Python verifier | Still separate from the common corpus |
| [Unmodified threaded Python](baselines/reports/python-clones.json) | 8 seeds, 2 submission orders, generation and replay | Worker annotations and shared-state races |

The nested random streams and compression changes also passed the 739
common frozen cases. The replay comparison retains the original generated
blob string and verifies the bytes consumed by the replay callback.

## Integer shrinking inside cloned streams

The default suite now has 117 families. The pinned Rust 0.53.8 oracle,
Racket, native Python engine and native Python frontend agreed on the
following two additions. Counts are per worker. Reproduction commands
are in [the protocol](properties/README.md#cloned-choice-streams).

| Campaign | Programs | Callbacks | Interrupted | Accepted edits | Programs improved | Failure replays |
|---|---:|---:|---:|---:|---:|---:|
| [Thresholds](properties/reports/clone-shrink.json) | 128 | 18,114 | 14,266 | 491 | 97 | 116 |
| [Signed windows](properties/reports/clone-window.json) | 160 | 16,067 | 11,814 | 346 | 78 | 128 |

All three workers also matched the previous 3,680 programs and the
576 earlier clone programs with three reductions. Across the four clone
reports each worker rejected 479 exhausted and 479 wrong-type replays
and reproduced 162 rescheduled draws. The two new frozen cases exercise
177 callbacks. See [F99](https://yrashk.com/aufheben/findings.html#F99)
for the deletion schedule. Coverage here stops at a single bounded
integer in the innermost stream. Sibling reductions, multi-draw
children and arbitrary concurrent schedules remain open.

## Two sibling clones

The two additions bring the default suite to 119 families. Racket, the
native Python engine and its public frontend matched Rust 0.53.8 on both
campaigns. Counts are per worker.

| Campaign | Programs | Callbacks | Interrupted | Accepted edits | Programs improved | Failure replays |
|---|---:|---:|---:|---:|---:|---:|
| [Thresholds](properties/reports/clone-siblings.json) | 320 | 29,105 | 17,995 | 909 | 229 | 257 |
| [Signed windows](properties/reports/clone-sibling-window.json) | 192 | 13,516 | 7,576 | 446 | 86 | 130 |

Each worker also reproduced 387 reordered schedules and rejected 387
exhausted and 387 wrong-type replays. The [paired examples](properties/fixtures/clone-shrink.json)
add 222 frozen callbacks. See [F100](https://yrashk.com/aufheben/findings.html#F100)
and [commands](properties/README.md#cloned-choice-streams). The tested
scope creates both children before drawing one integer from each. Larger
sibling sets, multiple child draws and interleaved creation remain open.

## Two integer draws in a cloned stream

The 121 default families include two new child pair families. Racket
and both native Python paths matched Rust 0.53.8 in the following
rechecks. Counts include the reduced regression and are per worker.

| Campaign | Programs | Callbacks | Interrupted | Accepted edits | Programs improved | Failure replays |
|---|---:|---:|---:|---:|---:|---:|
| [Initial campaign](properties/reports/clone-pair-before.json) | 384 plus 1 reduction | 28,652 | 12,596 | 1,263 | 266 | 296 |
| [Fresh single and nested children](properties/reports/clone-pairs.json) | 384 | 46,443 | 31,444 | 1,338 | 270 | 322 |

The first report preserves six frontend mismatches before the fix.
See [F101](https://yrashk.com/aufheben/findings.html#F101)
and [reproduction commands](properties/README.md#cloned-choice-streams).
All three paths also matched the preceding 1,376 clone programs and
three reductions, with 866 failure replays each. The new scope uses
two integers with identical bounds starting at zero, a sum threshold
and no intervening parent draws. Signed pairs, longer sequences and
mixed primitive reductions remain open.

For each of the 618 replayable failures, every worker rejected three
incompatible edits, substituting a Boolean for either draw separately
and exhausting the child on a third draw. That gives 1,854 negative
checks per worker.

## Signed child pairs

The default suite now has 124 families. With bounds containing zero,
Racket and the native Python engine and frontend reproduced the Rust
0.53.8 oracle on all three sets below. Counts are per worker.

| Check | Programs | Callbacks | Failure replays |
|---|---:|---:|---:|
| [Positive and negative sum thresholds](properties/reports/clone-pair-signed.json) | 768 | 51,562 | 453 |
| [Inclusive sum intervals](properties/reports/clone-pair-window.json) | 256 | 13,667 | 181 |
| [Small signed ranges](properties/signed_pairs.py) | 1,194 | 79,319 | 1,194 |

The grid covers all 303 combinations of range and starting pair for
−1..1, −2..2, −3..1, −1..3, −3..3, −4..2 and −5..5. Each minimum
was independently checked by enumeration. These are one-child cases
with two draws using identical bounds. Different bounds per draw,
ranges excluding zero and longer tapes remain open.
See [F102](https://yrashk.com/aufheben/findings.html#F102)
and [reproduction commands](properties/README.md#cloned-choice-streams).

Each path rejected 5,484 incompatible replays across these sets, one
exhausted tape and two substitutions of a Boolean for an integer per
failure. The earlier 768 nonnegative pair programs and one reduction
passed with 618 replays, as did the 3,680 programs in the 115-family
historical check.

## Child pairs with bounds excluding zero

Three new families bring the default suite to 127. Racket and both
native Python paths matched Rust 0.53.8 on these sets, including the
choice constraints and interrupted child observations. Counts are per
worker.

| Check | Programs | Callbacks | Failure replays |
|---|---:|---:|---:|
| [Above and below zero](properties/reports/clone-pair-offsets.json) | 768 | 47,646 | 506 |
| [Wide integer boundaries](properties/reports/clone-pair-wide.json) | 192 | 16,790 | 130 |
| [Finite offset check](properties/signed_pairs.py) | 480 | 26,752 | 480 |

Each worker rejected 3,348 incompatible replays across these sets.
The finite check covers 124 combinations of range and starting pair in
12 ranges. It includes singletons, mirrored ranges and three-value
windows centered at positive and negative powers of two with exponents
53, 63, 127 and 256. Each minimum was verified by enumeration.
See [F103](https://yrashk.com/aufheben/findings.html#F103)
and [commands](properties/README.md#cloned-choice-streams). The two child
draws still share bounds. Different bounds and longer sequences remain open.

The previous 1,792 signed and nonnegative pair programs plus the
reduced F101 case still matched on all three paths, including 1,252
independent failure replays per worker.

## Independent integer bounds in clones

The default suite now has 129 families. A single child can shrink two
integers with different maxima when both minima are zero. Two siblings
can each draw one integer with independent signed bounds. Counts below
are per worker for Racket and the two native Python paths against Rust
0.53.8. The first row includes both reduced witnesses.

| Check | Programs | Callbacks | Failure replays |
|---|---:|---:|---:|
| [Original unequal limits](properties/reports/clone-limits-before.json) | 256 plus 2 reductions | 19,643 | 199 |
| [Fresh unequal limits](properties/reports/clone-limits.json) | 512 | 39,628 | 385 |
| [20 pairs of upper bounds](properties/signed_pairs.py) | 620 | 33,227 | 620 |
| [Original sibling ranges](properties/reports/clone-sibling-bounds-before.json) | 192 plus 2 reductions | 13,424 | 121 |
| [Independent sibling ranges](properties/reports/clone-sibling-ranges.json) | 256 | 17,327 | 159 |

The original limits report preserves three discrepancies in the initial
Python reducer. The original sibling report preserves 24 Racket
discrepancies across two categories. All rows passed recheck with explicit replay, widening
and exclusion of the recorded value. See [F104–F106](https://yrashk.com/aufheben/findings.html#F104)
and [commands](properties/README.md#cloned-choice-streams). The previous
3,488 generated clone programs and three reductions also matched, with
2,277 independent failure replays per worker. Different lower bounds in
one child, longer sequences and mixed-type shrinking remain open.

The [original Rust frontend comparison](baselines/README.md#rust-and-python-clone-streams)
agreed with the original Python binding on 5,191 clone programs and
3,505 explicit replays across 16 reports. This covers draws, verdicts
and terminal status. Another 161 programs exceed the adapter's signed
64-bit range. See [F107](https://yrashk.com/aufheben/findings.html#F107).

### Clone sums beyond primitive widths

The 130th default family [clone-pair-primitive](properties/reports/clone-pair-primitive.json)
adds 192 programs and 11,960 callbacks near signed and unsigned limits.
Racket and both native Python paths matched the oracle, including 132
independent failure replays and 132 negative controls each for exhaustion
and wrong types at either draw. See [F108](https://yrashk.com/aufheben/findings.html#F108).

The [expanded original Rust comparison](baselines/reports/rust-clones.json)
covers 5,443 programs, 381,657 callbacks and 3,679 replays with zero
differences. Sixty previously excluded cases now fit the adapter. The
remaining 101 exceed a single primitive generator's input range. The
comparison checks callback values, verdicts and terminal status only.

### Filtered counted draws

The 131st default family combines variable-length sequences with
divisibility checks on the count. The [first 192 inputs](properties/reports/counted-filter.json),
three original campaigns and reductions in [F109](https://yrashk.com/aufheben/findings.html#F109)
and [96 fresh inputs](properties/reports/count-filter-fresh.json)
give 384 generated programs plus three reductions. Each of the
[ten worker paths](properties/README.md#filtered-counted-draws) matched
19,035 callbacks, including 14,038 rejections, with 274 passing runs and
113 filter health checks. These are generation checks only.

Julia 1.11.9 and Nim 2.2.4 also matched 512 historical counted programs
and one reduction across 9,366 callbacks. Each native verifier passed
739 fixture runs, 25,261 callbacks and 198 independent failure replays.
The counted programs use zero-based ranges with maxima through 32.
General counted shrinking and replay of counted failures remain open.

### Counted failure replay

The [replay campaign](properties/README.md#counted-failure-replay) adds
[128 initial failures](properties/reports/counted-replay.json) and
[64 failures after shrinking](properties/reports/counted-replay-shrunk.json).
All ten paths passed 657 positive replays and 1,577 negative variants
per worker, plus three removed-predicate controls per report, both live
and offline. The original Rust and Python bindings also matched on
[579 runs](baselines/reports/rust-counted.json). See F110–F112 in the
[findings register](https://yrashk.com/aufheben/findings.html). The native checks establish replay
of the resulting failures. Exact native counted shrink histories remain open.

### Counted failure histories with an empty minimum

The 132nd family adds [random starts](properties/reports/counted-zero-random.json),
[default budgets](properties/reports/counted-zero-range.json) and a
[fresh Python campaign](properties/reports/counted-zero-fresh.json).
Including the three pre-fix campaigns and their reductions, Racket,
Julia, Nim and both native Python paths each matched 936 generated
programs plus three reductions, 20,405 callbacks, 13,663 interruptions
and 646 actual replays. In 66 failing runs the initial count exceeded
the coarse pass cutoff of 10. See [commands](properties/README.md#shrinking-counted-draws-to-zero)
and [F113–F115](https://yrashk.com/aufheben/findings.html#F113).

The [original Rust comparison](baselines/reports/rust-counted.json)
now covers 1,518 counted programs, 50,387 callbacks and 838 replays.
Native shrink history coverage here is limited to zero-based counts
through 32 with a failure window including zero. Positive thresholds,
other dynamic shapes and other ports still need independent checks.

### Counted failure histories with a one-element minimum

The 133rd family adds a [reduced regression](properties/reports/counted-one-before.json),
[varied budgets](properties/reports/counted-one.json) and
[single-case budgets](properties/reports/counted-one-single.json).
Racket, Julia, Nim, native Python and its public frontend each matched
368 generated programs plus one reduction, 38,348 callbacks including
33,144 interruptions and 291 failure replays. Together with the empty
minimum campaigns each passed 1,308 histories and 937 replays. Each
also matched 36 live histories from the earlier [positive threshold corpus](properties/reports/counted-replay-shrunk.json).
See the [commands and bounds](properties/README.md#shrinking-counted-draws-to-one).

The [unmodified Rust and Python baseline](baselines/reports/rust-counted.json)
matched 1,887 programs, 88,735 callbacks and 1,129 replays on draws,
verdicts and status. For positive minima, full native histories remain
open for thresholds above one, count limits above ten, other callback
shapes and remaining ports. Replay alone covers additional thresholds.

### Counted failure histories with a two-element minimum

The 134th family covers minimum failing count two with count bounds
through ten. See the [first regression](properties/reports/counted-two-before.json),
[cache regressions](properties/reports/counted-two-cache-before.json),
[varied budgets](properties/reports/counted-two-fresh.json) and
[single-case budgets](properties/reports/counted-two-single.json).
Racket, Julia, Nim and both Python paths each matched 512 generated
programs plus three reductions, 57,123 callbacks including 45,846
interruptions and 377 actual replays. Each also reproduced the full
history of 15 earlier threshold-two failures. The [commands](properties/README.md#shrinking-counted-draws-to-two)
rerun these tests with the live Python oracle.

The [original bindings](baselines/reports/rust-counted.json) agreed
on draws, verdicts and status across 2,402 counted programs, 145,858
callbacks and 1,506 replays. See [F118–F119](https://yrashk.com/aufheben/findings.html#F118)
for the two Racket fixes. Full positive-count histories for larger
thresholds, larger bounds, combined filters, arbitrary callbacks
and remaining ports are still open.

### Count filters and failure windows

The 135th family combines rejection with a bounded failure predicate.
Across [the first campaign](properties/reports/counted-filter-window-before.json),
[varied budgets](properties/reports/counted-filter-window.json) and
[single-case budgets](properties/reports/counted-filter-window-single.json),
Julia, Nim, Racket and the two native Python paths each matched 512
generated inputs and one reduction. The 27,420 callbacks include 5,282
rejections and 16,530 interruptions. There were 223 passes, 10 filter
health checks and 280 failures. Every failure matched on positive replay
and stopped reproducing with a changed predicate. In 22 failures the
window began at one but the filter moved the minimum to two. In 160
programs the window contained no admissible count. All five paths
also passed the 1,823 earlier counted histories and 1,314 replays
with the new semantic checks enabled.

The [original binding baseline](baselines/reports/rust-counted.json)
also includes three separate boundary examples. Its totals are 2,918
programs, 173,327 callbacks and 1,788 replays. Native full-history
coverage for this family stops at minimum two with bounds through ten.
At c710593 four paths declined the minimum-three example and the Python
public API reproduced the final tape with a different history. The next
campaign closes that specific gap. See [commands](properties/README.md#count-filters-and-failure-windows)
and [F120–F122](https://yrashk.com/aufheben/findings.html#F120).

### Counted failure histories with a three-element minimum

The 136th family covers a maximum count of three and fixed or
count-dependent element bounds. Both smaller positive counts pass
or both are filtered out. Across the [initial campaign](properties/reports/counted-three-before.json),
[varied budgets](properties/reports/counted-three.json) and
[single-case budgets](properties/reports/counted-three-single.json),
the oracle reached 70 of 72 possible starting triples. The separate
[seed search](properties/reports/counted-three-starts.json) supplies all
72 independently. See the [commands and scope](properties/README.md#three-element-counted-minima).

Racket, Julia, Nim and both Python paths each matched 616 generated
inputs plus one reduction, 14,472 callbacks, 457 failure replays and
457 changed predicates. There were 5,286 rejections and 89 interrupted
deletions. The three [boundary witnesses](properties/reports/filtered-minimum-before.json)
also matched independently, including all 31 calls and the final tape
for F121. The five paths also passed the 2,336 earlier counted histories
and 1,594 replays. The [original Rust comparison](baselines/reports/rust-counted.json)
now covers 3,535 programs, 187,799 callbacks and 2,245 replays.
See [F123](https://yrashk.com/aufheben/findings.html#F123)
for a cache distinction. At this stage higher count limits for this minimum,
larger minima and arbitrary predicates remained open.

### Three-element minima with counts through ten

The 137th family extends the previous campaign to upper bounds from
four through ten. The [initial failures](properties/reports/counted-three-wide-before.json),
[varied budgets](properties/reports/counted-three-wide.json) and
[single-case runs](properties/reports/counted-three-wide-single.json)
contain 352 generated inputs and one reduction. Racket, Julia, Nim
and the two Python paths each matched 34,557 callbacks including
24,118 interruptions and 2,947 rejections. Each passed 231 explicit
replays and 231 changed-predicate controls. The [paired bound checks](properties/reports/counted-bound-shift.json)
add 695 callbacks and two more replays and controls per worker.

The shared sweep for one through three surviving elements also passed
2,956 earlier histories and 2,053 replays per worker. The separate
[older failure corpus](properties/reports/counted-replay-shrunk.json)
contributes eight more live comparisons at threshold three. Of its
64 histories, the three at threshold four and two at threshold five
had replay coverage only at this stage. Larger bounds, other predicates and
other ports remain open. See [commands](properties/README.md#wider-count-bounds)
and [F124](https://yrashk.com/aufheben/findings.html#F124).

The [unmodified Rust and Python comparison](baselines/reports/rust-counted.json)
now covers 3,890 counted runs, 223,051 callbacks and 2,478 explicit replays
on draws, verdicts and status.

### Counted minima of four and five

Families 138 and 139 cover fixed and count-dependent bounds through
ten, with and without divisibility filters. The [pre-fix reductions](properties/reports/counted-long-before.json),
[varied budgets](properties/reports/counted-long.json) and
[single-case budgets](properties/reports/counted-long-single.json)
exercise the following histories on Racket, Julia, Nim and both native
Python paths. All five matched the Python oracle on libhegel 0.53.8.

| Minimum | Histories including one reduction each | Failures | Started longer | Interrupted calls |
| --- | ---: | ---: | ---: | ---: |
| Four | 297 | 188 | 41 | 14,621 |
| Five | 297 | 169 | 30 | 7,330 |

Each path matched 45,327 callbacks, 357 blob replays and 357
changed-predicate controls. All 64 [earlier failures](properties/reports/counted-replay-shrunk.json)
now match in full on these paths, including the five remaining
four- and five-element histories. Each path also matched 3,311 earlier histories
(3,296 generated, 10 reduced and five witnesses) and 2,286 independent
replays across the previous counted campaigns. Reproduce with [these commands](properties/README.md#four-and-five-element-counted-minima).
See [F125](https://yrashk.com/aufheben/findings.html#F125) for a
case where the ordering of intermediate attempts matters.

The [unmodified Rust and Python comparison](baselines/reports/rust-counted.json)
matched 4,484 programs, 268,378 callbacks and 2,835 replays on draws,
verdicts and status. Positive minima above five, count limits above
ten for positive minima, other predicate shapes and the remaining
native ports still need full history comparisons.

### Counted minimum of six

Family 140 extends positive counted minima to six under the existing
limit of ten. The [initial run](properties/reports/counted-six-before.json)
found 19 unsupported Racket histories in 32 cases. Including one
reduction, [varied budgets](properties/reports/counted-six.json) and
[single-case budgets](properties/reports/counted-six-single.json),
the six-element suite has 305 histories, 17,078 callbacks and 193
failures. The native Julia and Nim encoders each differed on 193
replay strings before the [short-block fix](https://yrashk.com/aufheben/findings.html#F126).

[Rechecking four through six](properties/README.md#six-element-counted-minima)
matched 896 generated histories and three reductions on Racket, Julia,
Nim and both native Python paths against libhegel 0.53.8. Each path
also matched 550 independent replays and 550 changed predicates.
The [unmodified Rust and Python baselines](baselines/reports/rust-counted.json)
matched 4,789 counted runs, 285,456 callbacks and 3,028 replays on
draws, verdicts and status. [F127](https://yrashk.com/aufheben/findings.html#F127)
records the original search-order gap above six. Wider bounds, other
predicates and the remaining ports still need trace comparisons.

### Counted minima of seven through ten

Families 141–144 exercise each positive minimum through ten with fixed or
count-dependent bounds, filters and variable budgets. The [original campaign](properties/reports/counted-upper-before.json)
had 44 unsupported histories in 64 inputs. Including its four reductions
and two fresh campaigns gives 708 histories, 44,935 callbacks and 388
failures. The [Rust and Python baseline](baselines/reports/rust-counted.json)
matched on draws, verdicts and status across 5,497 counted programs,
330,391 callbacks and 3,416 explicit replays.

[Rechecking six through ten](properties/README.md#upper-counted-minima)
matched all 1,013 histories and 581 independent replays plus changed
predicate controls per path on Julia, Nim, Racket and both native Python
paths. Rechecking the earlier wide three, four and five campaigns matched
947 histories and 588 replays per path. Higher bounds, arbitrary predicates
and additional ports still need comparisons.

### Two C++ frontends on the same sample

At [bf82c6f](https://github.com/yrashk/aufheben/commit/bf82c6f), the
[shared sample](properties/reports/matrix.json) covers 146 families with six
inputs each. The standalone C++ worker matched 672 and declined 204.
The [upstream adaptation](implementations/cpp/adapted/README.md) matched
300 and declined 576. Neither returned an unequal trace. They share an
engine and differ in the public generator path and supported programs.

### F129 · Choice copying in integer tuples

The [pre-fix native Rust results](properties/reports/tuple-copies-before.json)
use the worker at d92b3bb with the expanded generator. Hegel found 26/64
plain and 20/64 mapped discrepancies and reduced each category to three
binary draws at budget 11. With the [same inputs](properties/README.md#copying-compatible-tuple-choices),
native Rust 1.100.1, OCaml 5.3.0, GHC 9.12.2, Clojure 1.12.6 on JDK 21,
Erlang/OTP 28 and Elixir 1.19.7 each matched 128 programs and both
reductions, as did Racket and the direct Python worker. These are generation
checks against hegeltest 0.6.1 / libhegel 0.53.8. They exercise a single
group of compatible integer draws. Multiple groups, dependent bounds and
nested spans remain outside this result.

The adapted C++ path then added tuples, constants and samples. It matched
all 128 F129 inputs and 144 more programs with seed 578137928590,
48 per family for product, tuple-copies and affine-copies with varied
budgets. Across the 147-family matrix all 23 worker paths matched all six
inputs in each of the two copy families. The C++ adaptation matched 318
of 882 inputs and declined the other 564. This sample supersedes the
146-family snapshot above.

### Swift counted reduction and short-tape encoding

Swift 6.4.2 on Linux x86-64 passed 10 engine tests, 6 Nassersala tests
and 9 Semantical tests. The standalone verifier matched 394 runs, 13,572
callbacks and 134 replays for Nassersala (345 skipped). Semantical and
the shared engine each matched 399 runs, 13,619 callbacks and 134 replays
(340 skipped).

The [intermediate campaign](properties/reports/swift-counted-deflate-before.json)
isolated 109 blob differences after adding reduction but before replacing
short zlib output. Each Swift package matched all 416 generated inputs,
5 reductions, 321 independent failure replays and 321 changed predicates
after the encoder and interrupted-draw fixes. A second seed (93077329874926)
gave 156 additional exact cases, 114 independent replays and 114 changed
predicates per path across both packages, Racket and direct Python.
The [commands](properties/README.md#swift-counted-regressions) cover
count-based windows, sizes and filters, excluding arbitrary element predicates.

### Odin counted reduction

Odin dev-2026-08-nightly:902106f passed 36 native tests, 399 frozen runs
and 134 failure replays, skipping 340 runs. On the [Swift campaigns](properties/README.md#swift-counted-regressions)
the Odin worker matched 572 generated inputs and five reductions with
435 independent replays and 435 changed predicates. With the second
command's seed changed to 27991633451226 and the worker changed to
`../implementations/odin/build/check`, it matched 156 fresh programs.
Both Swift packages, Racket and native Python agreed, including 123
independent replays and 123 changed predicates each.

### Lean counted reduction

Lean 4.37.1 passed `lake test` and 399 frozen runs, with 13,619 callbacks,
134 replays and 340 skips. It matched the 728 generated inputs and five
reductions from the Swift and Odin campaigns above, including 558 independent
replays and changed-predicate checks. The next 208 cases (seed
93205299604622182, 16 per family) matched across Lean, Odin, both Swift
packages, Racket and direct Python. Each replayed 168 failures and checked
168 changed predicates. The [Swift commands](properties/README.md#swift-counted-regressions)
apply with the seed and count above and worker arguments
`--worker ../implementations/lean/.lake/build/bin/checker` and
`--worker ../implementations/odin/build/check` added to the cross-check.

### Julia clone streams and wide cancellation

Julia 1.11.9 passed the 739-run suite including 25,261 callbacks and
198 failure replays. Against the [clone campaigns](properties/README.md#julia-clone-streams-and-wide-cancellation),
Julia, Racket and direct Python matched 488 generated cases, 316 independent
replays and 968 edited requests per worker. Julia also matched 1,024
historical inputs, eight reductions and 690 replays. Adding the Python
public frontend, all four paths matched 64 new cancellation programs,
54 failure replays and 295 edited requests each. Child sampling parameters
are inherited. Creation order fixes the nested tape while scheduling
controls the callback's draw order. Tested shrinking covers one or two
integer leaves in chains and one integer in each of two siblings.

### Signed 128-bit shrink boundary

[Reproduction](properties/README.md#signed-128-bit-shrink-boundary).
Julia 1.11.9 and Nim 2.2.4 each passed 739 frozen runs, 25,261 callbacks
and 198 replays. Together with Racket and direct Python they each matched
128 fresh and 128 historical programs, 250 independent replays and 250
changed predicates. Scalar search translates arbitrary-precision choices
to machine-sized distances before shrinking. This checks narrow intervals
around both signed boundaries. Large search distances remain unverified.

### Nim clone streams

Nim 2.2.4 passed all 739 frozen runs, 25,261 callbacks and 198 replays.
The [stream campaigns](properties/README.md#nim-clone-streams) matched 504
fresh programs, 338 failure replays and 2,197 edited requests per worker
on Nim, Julia, Racket and direct Python. Nim also matched 1,024 historical
programs and eight reductions. The full sample now includes all 108 stream
checks on Nim. General tree shrinking outside the listed schedules and
shrinking of public Nim callbacks remain open.

### Wide integer offsets and short dynamic blocks

Go 1.26.12, both C++ paths built with GCC 14.2.0, Nim, Julia, Racket and
direct Python matched [448 programs and one reduction](properties/README.md#wide-offset-failures).
Each path passed 413 independent failure replays and 413 changed-predicate
controls. The C++ paths share their reducer and writer. The adapted frontend
adds a local GMP generator. The Go worker and C++ engine translate large
offsets before searching narrow ranges. Arbitrary search distances remain
open. Both writers now handle short dynamic blocks including the
[75-byte witness](https://yrashk.com/aufheben/findings.html#F133).
Byte identity beyond 128 bytes and exceptional code tables remains open.

[Replay block widths](properties/README.md#replay-block-widths) adds 96
guaranteed failures, 96 replays and 96 changed predicates per path on the
same seven workers. In a separate rerun of the 128 original offset cases
and one reduction, Lean matched every input. Java, Ruby, TypeScript, C#
and F# each differed on 18 compressed blobs. All 90 pairs decompressed
to identical bytes. These remain exact encoding failures in those ports.

The 150-family matrix at `6ddb90c` exposes 40 compressed byte differences
on `replay-block-width`. Each of Clojure, C#, Elixir, Erlang, F#, Haskell,
Java, OCaml, Ruby and TypeScript differed on bodies of 48, 64, 65 and
128 bytes. Rechecking all 40 pairs showed identical decompressed payloads
and no trace differences after substituting the reference blob. The
published results preserve the original differences.

### Short replay blocks across ten native paths

The ten F133 writers above now match the [short replay campaigns](properties/README.md#patterned-replay-bodies).
Each matched 416 programs and one reduction, 370 independent failure
replays and 370 changed predicates. A further 128 patterned programs
matched on those ten plus Racket, native Python, Nim, Go and standalone
C++. Each also passed 128 replays and 128 changed predicates. Exact
compression remains unverified for longer bodies and exceptional Huffman
tables.

| Tested environments | Frozen runs matched | Replayed | Skipped |
| --- | ---: | ---: | ---: |
| Java 21.0.13, Ruby 3.4.6, TypeScript on Node 24.22.3, C# and F# on .NET 8.0.34 | 739 | 198 | 0 |
| Clojure 1.12.6 | 400 | 134 | 339 |
| Haskell GHC 9.12.2, Elixir 1.19.7, Erlang/OTP 28 | 398 | 134 | 341 |
| OCaml 5.3.0 | 523 | 198 | 216 |

Counts are per path. The [OCaml sampler](properties/README.md#ocaml-wide-offsets)
also matched the 300 additional inputs and four reductions that exposed
the old range limit and the invalid zero-bit extraction. Combined with the
first short-block campaign, that gives 716 generated programs, five
reductions, 475 independent replays and 475 changed predicates on OCaml.

### Filtered wide integers and native Rust

The [wide campaigns](properties/README.md#filtered-wide-integers) on Rust
1.100.1 matched 1,932 generated programs and six reductions, with 1,276
failure replays and as many changed predicates. The frozen corpus matched
523 runs and 18,096 calls with 198 additional replays and 216 skips.
The new sampler accepts arbitrary finite integer bounds. Scalar reduction
requires the translated endpoint magnitudes to fit in 64 bits. Multi-choice
reduction remains restricted to the documented shapes.

The filtered subset matched 128 programs and one reduction on each of
20 worker paths, with 125 replays and 125 changed predicates per path.
This includes both C++ paths, both Python paths and Racket. Odin and the
two Swift paths remain outside that wide-range claim. The mathematical
comparison in [F135](https://yrashk.com/aufheben/findings.html#F135)
checks the reference itself for missed smaller failures.

### Interleaved clone schedules and Ruby

The [interleaving and cancellation checks](properties/README.md#interleaved-clone-schedules)
matched 448 programs, 239 independent replays and 239 changed predicates
per path on Ruby 3.4.6, Racket, both Python workers, Nim and Julia. A
separate replay pass over the first 320 programs exercised 969 edits per
worker, including 123 rescheduled callbacks and 95 exclusions of the
recorded integer. [F136](https://yrashk.com/aufheben/findings.html#F136)
records a corrected test harness error in the wide predicate control.

Ruby matched 1,088 historical programs and four reductions, including 235
replays and 235 changed predicates. Its frozen verifier matched 739 runs,
25,261 calls and 198 replays. Run `sh implementations/ruby/test.sh` to
exercise both public APIs against the eight-seed Python sibling baseline
in both orders, including explicit replay. Regenerate the baseline with
`cd baselines && python -I python_clones.py` using the pinned Python wheel.
The Ruby check is sequential. General clone reduction, concurrent callbacks
and counted failure reduction remain unverified on Ruby.

### Nested scalar shrinking in Ruby

Ruby 3.4.6, Racket, Julia, Nim and both Python worker paths matched
[288 fresh nested programs](properties/README.md#nested-scalar-shrinking)
and 230 replays and predicate changes per path. Ruby also passed a combined
1,024-case run including those programs, previous campaigns and archived
inputs. All 713 failures reproduced and stopped reproducing under changed
predicates. This covers single integers in chains of up to four clones,
with wide offset windows up to depth three.

The public test suite caught and [resolved a keyword change](https://yrashk.com/aufheben/findings.html#F137).
Both APIs exercised the 118-call reduction and one-call replay. The frozen
corpus remained at 739 runs, 25,261 callbacks and 198 replays. Sibling
shrinking and reduction of multiple choices within one clone remain open.

### Sibling integer reduction in Ruby

Ruby 3.4.6 matched 960 historical programs and two reductions, with
667 successful replays and 667 changed predicates. The [new checks](properties/README.md#opposite-sibling-offsets)
matched on Ruby, Racket, Nim, Julia and both Python paths. Each path ran
320 fresh programs, 219 independent failure replays, 219 predicate changes
and 1,554 schedule, type, exhaustion and bound edits. Each Ruby public API
also checked that reversing draw order kept the same blob and the same
111 calls, then reproduced the failure in one call.

With the two additional frozen clone files, the Ruby verifier now matches
754 runs and 25,905 calls with 211 independent replays. It skips nine cases
requiring reduction of two integer draws from a single child. Larger sibling
groups, dynamic branch creation and concurrent schedules remain open.
The wide campaign measures the shared worker. The hiasinho generator still
enforces its original signed 64-bit bounds.

### Two integer choices in one Ruby branch

The [nested pair checks](properties/README.md#nested-pair-limits) matched
608 fresh programs on Ruby 3.4.6, Racket, Julia, Nim and both Python paths.
Each path matched 443 independent replays, 443 changed predicates and 2,928
replay edits. Those edits include 135 wider ranges and 135 ranges excluding
the recorded value. Ruby also matched 3,712 archived inputs and three
reductions, with 2,604 independent replays and as many changed predicates.

Run `sh implementations/ruby/test.sh` for the standalone verifier and
both Ruby API suites. All nine previously skipped clone cases now run.
The selected frozen files cover 763 runs, 26,554 callbacks and 220 replays.
The branch reducer supports a single chain ending in two integers with
equal bounds or two zero lower bounds. The hiasinho API retains its signed
64-bit limit. Larger leaves, more general branch trees, and counted failures
are still outside this claim.

### Counted continuations and the Ruby worker

Ruby 3.4.6 now runs all 157 sampled families on its shared worker. Both
Ruby API suites exercise counted draws, failure replay and a changed
predicate. The standalone verifier matched 763 frozen runs, 26,554 callbacks
and 220 replays. Positive failing minima were tested through maximum count
ten. Larger bounds through 65 cover filtering and reductions to zero.
General predicates over the elements remain open.

The [continuation campaign](properties/README.md#counted-continuation-limit)
exposed a transient error in Lean, Odin and both Swift paths. A failing
zero probe affected the next callback even though the reference discarded
it. See [F138](docs/findings.json) and the
[reduction](properties/reports/counted-continuation-before.json).
After the fix those four paths, Ruby, Racket, Nim, Julia and both Python
paths each matched 1,088 fresh programs and one reduction, including 711
independent failure replays and 711 changed predicates. Ruby also matched
2,304 replay checks including 64 complete histories.

The six-case matrix across 23 workers records 13,631 matches, zero unequal
traces and 8,035 unsupported or errored comparisons. Only 36 of 157 families
matched all six cases on every worker. These results measure the selected
programs and worker paths. Public API coverage is tracked separately.

### Go counted draws and exact lengths

Go 1.26.12 with CGO disabled matched 816 of 948 sampled cases. The remaining
132 involve cloned streams. Run `go test ./...` and `go vet ./...` from
`implementations/go` with `CGO_ENABLED=0`. The frozen verifier matched 739
runs, 25,261 callbacks and 198 failure replays. The public API tests compare
callback counts at six minima, reproduce failures and change the predicate.

The [exact-length checks](properties/README.md#exact-length-failures) cover
positive minima through maximum ten. The [first campaign](properties/reports/go-counted-before.json)
exposed three callback differences in two families. F139 records why the
same count group was visited twice. Both Go and Ruby matched the archived
5,312 generated programs, 18 reductions and two witnesses, with 3,347
independent replays and 3,347 changed predicates each. Go also matched
2,304 replay checks, including 64 histories. These campaigns overlap.

After the fix, Go, Ruby, Racket, Nim, Julia, both Python paths, Lean,
Odin and both Swift paths matched 672 generated cases and both reductions.
That includes 128 fresh exact-length programs. Each path matched 445
independent failure replays and 445 changed predicates. Across all 23
workers the 158-family matrix has 13,799 matches, zero unequal traces and
8,005 unsupported or errored comparisons.

### Go child streams and idle chains

Go 1.26.12 now generates nested children and replays their failures.
The [idle chain checks](properties/README.md#idle-clone-chains) matched
640 fresh programs on Go, Ruby, both Python paths, Nim, Julia and Racket.
Each worker reproduced 418 failures, rejected 418 changed predicates and
matched 3,162 edited replay checks. These include 393 reordered callbacks
and 312 pairs of widened and excluding bounds. Go also matched 576 archived
programs, three reductions, 235 replays, 235 changed predicates and 1,372
replay edits.

The public Go tests check a pinned nested blob and isolate siblings over
64 seeds. Go matched 870 of 954 sampled programs. All 84 remaining cases
require shrinking failures in cloned streams. Across the 18 families
requesting this step, 24 samples passed without encountering a failure.
Those matches give no evidence about shrinking.

### Go scalar child reduction

The [unsigned boundary campaign](properties/README.md#unsigned-boundaries-in-cloned-streams)
compared Go 1.26.12, Racket, Ruby, Nim, Julia and both Python paths.
All seven matched 320 fresh programs and one reduction, with 214 independent
failure replays and 214 changed predicates per worker. Each worker matched
1,498 edited replays, including 214 widened ranges and 214 ranges excluding
the recorded integer. Finding F140 records the unsigned conversion bug
and its [reduced example](properties/reports/go-clone-offset-before.json).

Go also matched 864 archived cases and three reductions, with 479 replays
and 479 changed predicates. The public Go tests check both interruption
counts and a replay beyond 2⁶³. The worker matched 891 of 960 programs.
The remaining 69 cases require reduction of two siblings or a nested pair.
The scalar search uses signed 64-bit distances from the nearest value
to zero. A wide endpoint alone does not exceed that limit.

### Go sibling streams

The [sibling boundary campaign](properties/README.md#sibling-integer-boundaries)
compared Go 1.26.12, Racket, Ruby, Nim, Julia and both Python paths.
All seven matched 384 fresh programs, 272 independent replays and 272
changed predicates each. The 1,978 replay edits per worker include 272
rescheduled callbacks and 173 pairs of widened and excluding ranges.
Go matched another 960 archived programs, two reductions, 667 failure
replays and 667 negative controls.

The public Go API test creates two children before either draws. Both
orders matched 98 callbacks including 71 interruptions and reproduced
the same blob. The matrix matched 913 of 966 cases for Go. All 53
remaining cases require reduction of two draws in a single child.

### Go nested pairs

The [pair transfer campaign](properties/README.md#transferring-a-sum-inside-one-child)
compared Go 1.26.12, Racket, Ruby, Nim, Julia and both Python paths.
Each matched 480 fresh programs, 351 independent replays, 351 changed
predicates and 2,442 replay edits. Of 128 transfer cases, 122 found a
failure and reached the smallest possible first value with the second
at its upper bound. Six generated no failure. Go also matched 3,712
archived pair programs, three reductions, 2,604 independent replays and
2,604 negative controls.

The public tests cover equal bounds, unequal upper bounds and a singleton
second range. For Go all 972 cases in the 162-family matrix matched.
This sample does not establish general shrinking. The tested pairs share
bounds or both start at zero. The Go pair reducer limits each search
distance to 2⁶⁰. Larger trees and the remaining public API gaps are
tracked in the [Go guide](implementations/go/README.md).

Rechecking earlier clone shapes after adding the pair passes matched
2,528 generated cases and six reductions, with 1,632 independent replays
and 1,632 changed predicates. These cases overlap the earlier campaigns.

### Adapted C++ collections

GCC 14.2.0 with C++20 ran 18 selected upstream cases and local tests.
The adapted standalone verifier matched 643 frozen runs, 22,281 callbacks
and 198 failure replays. It reported 96 runs outside its selection. The
original from-scratch verifier matched all 739 frozen runs, 25,261 calls
and 198 replays. The [adaptation notes](implementations/cpp/NATIVE.md#collection-adaptation)
describe the pinned header, local collection handle and shared engine.

The [precision campaign](properties/README.md#precision-in-unique-collections)
matched 128 new unique collections and 464 fresh programs from 29
existing families on both C++ workers, Go, Racket, Ruby, Nim, Julia and
both Python paths. Each path matched 136 independent failure replays and
136 changed predicates. The adapted worker matched 546 of 978 matrix
cases. Its public API includes more collection generators than this worker
currently exercises. See the [tested scope](implementations/cpp/adapted/examples/README.md#collections-and-failure-replay).

### Adapted C++ nested generators

GCC 14.2.0 with C++20 passed the 18 selected upstream cases, native
generator checks, replay and a negative control. The adapted verifier
matched 666 frozen runs, 22,986 callbacks and 198 replays. The remaining
73 runs include text, binary, network addresses, UUIDs, dictionaries or trees.

The [nested campaign](properties/README.md#nested-alias-paths) matched
528 fresh inputs in 11 existing families and 128 new alias programs on
both C++ workers, Go, Racket, Ruby, Nim, Julia and both Python paths.
The adapted worker matched 600 of 984 sampled inputs across 164 families.
Across 23 paths, 14,477 inputs matched, 8,155 were unsupported or errored
and no completed comparison differed. All prior matrix inputs were retained.
This campaign covers generation with varied budgets. Nested failure
reduction needs separate evidence.

### Clojure frontend adaptation and signed endpoints

Clojure 1.12.6 on OpenJDK 21.0.13 ran both [independently written](implementations/clojure/README.md)
and [adapted](implementations/clojure/adapted/README.md) frontends. Each
passed 300 assertions, 400 frozen runs, 13,620 callbacks and 134 replays,
with 339 excluded runs. Both matched 320 of 990 matrix cases. The two
paths exercise different property macros and share the native Clojure engine.
The [signed-endpoint campaign](properties/README.md#signed-endpoints)
matched 96 generated runs, 51 independent replays and 51 changed predicates
per worker across both Clojure, C++ and Python paths, Go, Ruby, Racket,
Julia and Nim. Across all 165 families and 24 native paths, 14,935 sampled
inputs matched and 8,825 were unsupported or returned errors. There were
no differences on completed comparisons.

The [unmodified Clojure binding](baselines/README.md#generated-property-sample)
on JDK 25.0.5.1 attempted 340 matrix inputs across 57 families. It matched
176 runs, differed on 137 and returned 27 errors. It skipped 650 inputs.
Of 150 replay requests, 134 repeated the seeded search and 16 returned
errors. Its separate frozen report reproduced byte for byte.

### Dependent intervals across Clojure, Elixir and Erlang

The [compact interval campaign](properties/README.md#compact-dependent-intervals)
matched 344 generated inputs and one reduced witness on 17 native paths.
Both Clojure frontends, Elixir and Erlang also matched 3,776 historical
inputs each. Their public tests check callback 11 and reject a stale tape
whose third choice is outside the recomputed interval. This scope covers
generation and prefix mutation. General dependent shrinking remains open.

| Native path | Frozen runs | Callbacks | Replays | Skipped | Matrix matches out of 996 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Clojure 1.12.6, each frontend | 463 | 15,516 | 134 | 276 | 350 |
| Elixir 1.19.7 | 461 | 15,483 | 134 | 278 | 319 |
| Erlang OTP 28 | 461 | 15,483 | 134 | 278 | 319 |

The 166-family matrix retained all earlier inputs. Across 24 paths,
15,133 inputs matched, 8,771 were unsupported or errored and no completed
comparison differed. [Separate original runs](baselines/README.md#original-elixir-and-erlang-on-generated-properties)
use the same inputs and compare callback observations only.

### Dependent draws across all 24 workers

Rust, OCaml, Haskell, Lean, Odin and both Swift frontends now support the
third integer draw bounded by the first two. All 24 workers matched
[472 generated programs and one reduction](properties/README.md#dependent-sampling-cutoff).
This covers generation and prefix mutation. General shrinking across
dependent choices remains open.

The 167-family [matrix](properties/reports/matrix.json) retained all 996
prior inputs and added six. Of 24,048 native comparisons, 15,518 matched
exactly and 8,530 were unsupported or errored. No completed trace differed.
All workers matched all six cases in 47 families. Seven workers matched
all 1,002 inputs. The [19 original bindings](baselines/README.md#generated-callback-comparisons)
have separate callback results.

### Ruby generator adaptation

The [meganemura adaptation](implementations/ruby/meganemura-adapted/README.md)
shares the Ruby engine and runs selected upstream generators. Both Ruby
workers matched 1,002 matrix requests, 856 generated inputs and one reduced
case. Each verifier completed 763 runs, 26,554 callbacks and 220 replays.
The Ruby test script passed 133 tests with 8,288 assertions on CRuby 3.4.6.
This includes a changed-predicate control and checks that the portable
compiler constructs the adapted classes.

The 25 worker paths now report 16,520 exact matches, zero completed
differences and 8,530 unsupported or errored requests. The sample inputs
and 19 baseline reports are unchanged. The additional worker measures
a frontend path on the same engine. Framework integration, state machines
and full settings support remain open for this adaptation.

### Elixir generator adaptation and mixed tuples

The [adaptation](implementations/elixir/adapted/README.md) retains
mvkvc generator code and shares the native BEAM engine with the scratch
frontend. Both matched 330 of 1,002 matrix requests and skipped or
errored on 672. Each passed 466 frozen runs, 15,644 callbacks and 134
replays, skipping 273 runs. On Elixir 1.19.7 and OTP 28.5.0.9 the two
Mix projects passed eight and twenty tests respectively. The scratch
project also passed 26 selected upstream tests.

The [campaign](properties/README.md#elixir-mixed-tuples) includes an
independent Racket comparison and an injected choice error. See
[F142](https://yrashk.com/aufheben/findings.html#F142). Arbitrary
multi-choice shrinking and full nested span semantics remain open.

### Zig and Common Lisp (SBCL)

Two from-scratch implementations run their own engines and expose separate
standalone verifiers. The [cross-check](properties/README.md#zig-and-common-lisp-scalar-campaigns)
compares the same generated and reduced programs with Racket. Each worker
matched all 1,533 comparisons and all 258 failure replays and rejected
the corresponding changed-predicate controls.

| Implementation | Frozen runs | Callbacks | Replays | Skipped | Fully matched families / 167 | Exact inputs / 1,002 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| [Common Lisp, SBCL 2.5.2](implementations/sbcl/README.md) | 466 | 15,644 | 134 | 273 | 55 | 330 |
| [Zig 0.14.1](implementations/zig/README.md) | 461 | 15,483 | 134 | 278 | 45 | 277 |

The matrix now has 28 worker paths, 17,462 exact matches, 10,594 unsupported
or errored inputs and zero completed differences. The 19 original binding
reports are unchanged. Zig accepts signed i128 bounds and SBCL supports
larger integers. Both still lack general multi-choice shrinking and many
generator families.

## OCaml and Rust adaptations

Both [OCaml](implementations/ocaml/adapted/README.md) frontends matched
74 complete families (444 inputs). Both [Rust](implementations/rust/adapted/README.md)
frontends matched 73 complete families plus one product input (439 inputs).
Each pair shares its language's engine. The expanded matrix covers 30 worker
paths and 167 families with six inputs each. Of 30,060 comparisons, 18,350
matched exactly and 11,710 were unsupported or errored. No completed trace
differed. The 19 original baseline reports remain separate.

## Zig mixed tuple generation

[Zig 0.14.1](implementations/zig/README.md) now completes 48 families.
Product, affine copies and tuple copies each gained six matches.
The frozen check matched 466 runs, 15,644 callbacks and 134 replays,
with 273 skipped. Across the matrix, 18,368 inputs matched and 11,692
were unsupported or errored. No completed comparisons differed.

The [cross-language run](properties/README.md#zig-mixed-tuples-and-empty-tapes)
matched 576 product programs and one reduction across 14 worker paths.
Zig still lacks general multi-choice shrinking and nested generators.

## Erlang tuple mutation and oracle validation

[Erlang on OTP 28.5.0.9](implementations/erlang/README.md) now matches
55 complete families (330 inputs). The matrix gained five product matches,
bringing the totals to 18,373 exact matches, 11,687 unsupported or errored
inputs and zero differences among completed traces.

[Independent tuple validation](properties/README.md#erlang-mixed-tuples)
checked the field order, scalar constraints, transformations and stopping
rule on 640 generated inputs and two reductions across 15 worker paths.
Multi-choice mutation and general shrinking remain open for Erlang.

## Bounded lists across Erlang, Elixir and OCaml

[Generation and replay evidence](properties/README.md#bounded-lists-and-replay-on-the-beam)
covers fixed lengths, continuation decisions, large integers, booleans and samples.

| Paths | Complete families | Matching inputs | Frozen runs | Callbacks | Failure replays | Skips |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Erlang and both Elixir frontends, each | 62 | 376 | 538 | 17,862 | 134 | 201 |
| Both OCaml frontends, each | 76 | 460 | 602 | 20,473 | 198 | 137 |

Each path also matched four of six nested inputs, already included in its
input count. Across all paths the matrix gained 170 exact matches for a total
of 18,543 matches, 11,517 unsupported or errored inputs and zero differences
among completed comparisons. Independent replay of 504 BEAM list failures
per path does not count toward full list shrinking.

## Fixed pair shrinking on the BEAM

Erlang and both Elixir paths now match 65 full families and 394 inputs
each. The three new families cover fixed pairs with small, byte-boundary
and wide nonnegative bounds. [Five-worker checks](properties/README.md#fixed-pair-reduction-on-the-beam)
include 263 replays and changed predicates per worker. Erlang passed 18
tests, standalone Elixir 11 and adapted Elixir 23. Variable-length
reductions remain open. The matrix now has 18,597 matching inputs,
11,463 unsupported or errored inputs and zero completed differences.

## Zig bounded lists

[Zig 0.14.1](implementations/zig/README.md) now completes 55 families
with 337 matching inputs. The seven new families cover bounded lists,
fixed vectors, Boolean flags and sampled sequences. Eleven native tests
passed. The frozen verifier matched 537 runs, 17,830 callbacks and
134 replays, with 202 skips. See [fresh and historical checks](properties/README.md#zig-bounded-lists).

## Variable list shrinking on the BEAM

Erlang and both Elixir paths gained all eleven variable list sum
families, reaching 76 complete families and 460 matching inputs each.
The native verifiers matched 602 runs, 20,473 callbacks and 198
failure replays per path with 137 skips. Erlang passed 19 tests,
Elixir 13 and adapted Elixir 25. See the [five-worker campaign](properties/README.md#variable-list-reduction-on-the-beam)
for replay evidence and the interrupted deletion regression.

Including the preceding Zig results, the 30-path matrix has 18,837
matches, 11,223 unsupported or errored inputs and zero completed
differences. These counts cover the pinned six inputs per family.

The [interrupted list cross-check](properties/README.md#interrupted-list-cross-check)
matched 112 generated inputs, four reductions, 113 replays and 113
changed predicates on each of 21 worker paths. Deliberately deleting
one repeated interruption was detected on all 16 control programs.

## SBCL collection generation and mutation

SBCL 2.5.2 now matches 69 of 167 complete families and 414 of 1,002
inputs. The 14 additional families cover bounded lists, tuples, branches,
aliasing and nested records. The standalone verifier matched 550 runs,
18,247 callbacks and 134 failure replays with 189 skips. The
[collection campaigns](implementations/sbcl/MAINTENANCE.md#collection-campaigns)
compared 3,016 generated programs and 13 reductions on both SBCL and
Racket with zero differences. This includes the reduced regressions
for [whole pairs](properties/reports/sbcl-records-before.json) and
[shifted choices](properties/reports/sbcl-prefix-before.json).

The 30-path matrix now records 18,921 exact matches, 11,139 unsupported
or errored inputs and zero completed differences. Collection failure
shrinking remains open in SBCL.

## Haskell nested collections and replay

GHC 9.12.2 passed 16 native examples, including the three unchanged
Zizek examples. The verifier matched 550 frozen runs, 18,247 callbacks
and 134 replays, with 189 skipped. The [collection campaigns](implementations/haskell/MAINTENANCE.md#collection-campaigns)
matched 3,048 generated inputs and nine reductions on Haskell, SBCL and
Racket. Separately, Haskell matched 1,478 historical scalar and list
failure replays and the passing events and consumed tapes for all
1,478 changed predicates. The replay-only check skipped 2,627
nonfailures. Replay does not establish list shrinking coverage.

Haskell gained 15 complete families, reaching 69 of 167, and 89 exact
inputs, reaching 414 of 1,002. The 30-path matrix now has 19,010 exact
matches and 11,050 unsupported or errored cases. There were no completed
differences on these inputs.

## Clojure bounded collections and retries

The independent and adapted frontends now match 80 of 167 families each,
up from 58. Each matched 480 of 1,002 matrix inputs. They share one
Clojure engine and run in separate JVMs. The 30-path matrix totals
19,258 exact matches, 10,802 unsupported or errored inputs and zero
completed differences.

On Clojure 1.12.6 and OpenJDK 21.0.13, each frontend passed 317 assertions
in 11 tests and five selected unmodified upstream test forms. Each
verifier matched 564 runs, 19,159 callbacks and 134 failure replays with
175 skips. The [cross-check](implementations/clojure/examples/README.md#nested-collections-and-replay)
covered both paths and Racket with 3,540 generated inputs, ten reductions,
119 replays and 119 changed predicates per path. It includes the
[BigInt size regression](properties/reports/clojure-flatmap-before.json).
Variable-length sum failures support independent replay. General collection
shrinking beyond fixed integer pairs remains open.

## Fixed pairs and Zig replay (F154)

The 30-path matrix now has 19,276 matching programs, 10,784 unavailable
or errored runs and zero differences among completed comparisons.
Zig 0.14.1 gained three complete families (18 cases), reaching 58/167
families and 355/1,002 matches. Its [pair and tape checks](implementations/zig/MAINTENANCE.md#replay-and-pair-checks)
include 384 new varied-budget programs, 906 strict replay controls and
128 fresh integer tapes. General variable-length shrinking remains open.

With hegeltest 0.6.1 and libhegel 0.53.8, the [reduced Zig failure](properties/reports/zig-pair-limit-before.json)
showed that all 24 pair-capable paths could exceed 500 accepted improvements.
After the fixes at f85c4a9 and 2745384, all 24 matched the six scored
wide-pair programs and the [nine supplemental cases](properties/README.md#fixed-pair-improvement-limit),
including 216 independent replays and 216 changed predicates across paths.
Neither Swift path, Haskell, Lean, SBCL nor Odin has complete wide-pair
coverage. The supplemental cases do not increase the ranking denominator.

## Position sampling and filter retries (F155)

Zig 0.14.1 at e6dae4d matches 409/1,002 programs and 67/167 complete
families. The nine additions cover permutations, subsequences, repeated
populations, dictionaries and their capacity boundary, dependent Boolean
lists, integer filters, filter boundaries and discarded draws. Across 30
paths the matrix records 19,330 matches, 10,730 unavailable or errored runs
and zero completed differences. The standalone Zig corpus still skips
185 runs. See [limits and commands](implementations/zig/examples/README.md#positions-dependent-lists-and-filters).

Zig, Racket and native Python matched 1,028 collection programs and
three reductions each. Against hegeltest 0.6.1 and libhegel 0.53.8, all
17 filter-capable paths matched the 192 original programs and two
reductions after the Zig mutation fix. The [retry control](properties/README.md#filter-retry-visibility)
detected all 16 deliberately shortened traces.
All 17 also matched 384 fresh filter programs and 96 discard programs
(8,160 worker comparisons). These extra campaigns are outside the ranking.

## Swift collections and structural spans (F156)

At 581fa80 both Swift frontends match 565/1,002 programs and 93/167
complete families, up 167 cases and 28 families per path. The shared
engine, Nassersala and Semantical passed 13, 9 and 11 tests respectively
on Swift 6.4.2. Each verifier matched 573 runs, 19,447 callbacks and 134
independent replays with 166 unsupported runs. Across all 30 paths the
matrix records 19,664 matches and 10,396 unavailable or errored runs,
with zero differences in completed comparisons.

The [Swift campaigns](implementations/swift/examples/README.md#collections-and-filter-retries)
covered 2,052 generated programs (1,504 fresh and 548 saved) and six
reductions per checker. Each also matched 906 independent list replays,
906 changed predicates, 64 saved mixed tapes and 128 fresh ones. These
exercise shared Swift logic through three entry points. They do not
establish full upstream API coverage or general list shrinking.

The [nested campaign](properties/reports/swift-nested-before.json) used
seed 1451772, 96 varied-budget cases and the pinned hegeltest 0.6.1 and
libhegel 0.53.8. Before the fix, 26 cases differed. Both Swift paths and
the 18 other paths covering this family matched all 96 programs and the
reduction. See [reproduction instructions](properties/README.md#nested-generator-spans).

## Odin collections and fixed-pair history (F157)

Odin dev-2026-08-nightly 902106f at c673f74 matched 587/1,002 programs
and 97/167 complete families, adding 185 cases and 31 families. Its 43
tests passed with memory tracking. The verifier matched 573 runs, 19,447
callbacks and 134 replays, skipping 166 unsupported runs. The 30-path
matrix has 19,849 matches, 10,211 unavailable or errored runs and zero
differences among completed comparisons.

The [Odin guide](implementations/odin/MAINTENANCE.md#collections-and-sum-reduction)
records the commands, replay checks and bounds. Odin, Racket and both
Swift paths matched 1,504 fresh collection programs each. To repeat
after generating the two reports, run from `properties/` in Bash.

```bash
base=../implementations/swift
python recheck.py /tmp/od179a.json /tmp/od179b.json --worker ../implementations/odin/build/check \
  --worker "$base/nassersala/.build/debug/Check" --worker "$base/semantical/.build/debug/Check" \
  --worker "racket ../implementations/racket/worker.rkt"
```

Against hegeltest 0.6.1 and libhegel 0.53.8, all 25 pair-capable paths
matched [384 fresh pairs and ten cache witnesses](properties/README.md#fixed-pair-cache-observations).
The Rust observer can return a previously probed final failure without a
visible acceptance. The stronger history checks also passed 1,984 generated
pairs, four reductions and nine shrink-limit witnesses on Odin. These
supplemental comparisons do not change the scoring denominator.
General list shrinking, wider sums and complete API parity remain open.

## Zig nested generators and distinct integers

Zig 0.14.1 at 38c2f73 matched 475/1,002 matrix programs and all six cases
in 78/167 families. The eleven additional families cover records, nested
sequences, branch aliases, sets and distinct lists. Across the 30 paths,
19,915 cases matched, 10,145 were unavailable or errored and none differed
among returned traces.

[Commands and limits](implementations/zig/examples/README.md#nested-choices-and-uniqueness)
cover 1,424 generated programs and one minimized regression on Zig, Odin,
both Swift paths and Racket against hegeltest 0.6.1 and libhegel 0.53.8.
The [distinct integer check](properties/README.md#distinct-integer-traces)
also tests the oracle independently of worker output. Composite failure
minimization remains open in Zig.

## Distinct collections in Haskell and SBCL

At c26a19e, Haskell (GHC 9.12.2) matched 438/1,002 matrix cases and all
six examples in 73/167 families. SBCL 2.5.2 matched 492/1,002 cases and
82/167 families. Both gained four uniqueness families. SBCL also gained
nine filter, position sampling and dependent collection families.
Across 30 paths the matrix records 20,017 matches, 10,043 unavailable
or errored runs and zero differences among returned traces.

[Reproduction commands](implementations/sbcl/MAINTENANCE.md#retry-and-position-checks)
cover 1,376 fresh programs against hegeltest 0.6.1 and libhegel 0.53.8,
including the 512 checked on both ports. The
[filter validator](properties/README.md#filter-trace-validation) checks
the reference traces independently. General collection shrinking is
still open in both ports.

## Lean and Haskell collection coverage

At 9abab0e the Lean 4.37.1 worker matched 600/1,002 cases and all six
examples in 100/167 families. Haskell (GHC 9.12.2, source at 9e305cd)
matched 492/1,002 and 82/167 families. Across all 30 paths the matrix
records 20,238 matches, 9,822 unavailable or errored runs and zero
differences among returned traces.

The [initial Lean worker](properties/reports/lean-spans-before.json)
registered extra sample and branch spans. The corrected implementation
matched all 864 programs and seven reductions, including F158. See
[Lean reproduction commands](implementations/lean/examples/README.md#structural-choices-and-replay)
and the [Haskell guide](implementations/haskell/README.md) for campaigns
against hegeltest 0.6.1 and libhegel 0.53.8. General collection shrinking,
recursive trees and broader public API coverage remain open.

Lean, Haskell, SBCL, Zig and Racket each matched 1,944 fresh programs,
724 historical inputs and six reductions. The negative controls caught
all 48 changes on Lean. These checks supplement the matrix sample.

## Rust structural generation and binary trees

The from-scratch and adapted Rust workers at 838dcd26 (rustc 1.100.1)
each matched 600/1,002 cases and all six examples in 100/167 families,
up from 73. They share a native engine. The matrix now has 20,560 matches,
9,500 unavailable or errored cases and no differences among returned
traces across 30 paths.

Both passed the [collection campaigns](implementations/rust/examples/README.md#structural-collections-and-binary-trees)
and [15-path binary tree checks](properties/README.md#binary-tree-attempts)
against hegeltest 0.6.1 and libhegel 0.53.8. General recursive shrinking,
nonbinary recursion and full public API coverage remain open.

## Nested choices on the BEAM and OCaml

Erlang and both OCaml paths at 7ba6010 and both Elixir paths at e3cf6f6
each matched 576/1,002 matrix inputs. Each passed all six cases in 96/167
families, up from 76. Across 30 paths the matrix records 21,140 matches,
8,920 unavailable or errored inputs and zero differences in returned traces.

Using Elixir 1.19.7, OTP 28.5.0.9 and OCaml 5.3.0, each of these five
paths matched 637 frozen runs, 22,058 callbacks and 198 failure replays.
Each skipped 102 runs. Native tests passed for Elixir (19), its adaptation
(31), Erlang (25) and both OCaml Dune targets. The Elixir and OCaml
frontend pairs each share their language's engine. The
[branch and replay campaigns](properties/README.md#nested-choices-and-branch-selectors)
also check invisible selector changes. General nested shrinking and
complete frontend coverage remain open.

## Zig variable-length lists

Zig 0.14.1 at 5d46ec1 matched 541/1,002 matrix programs. All six cases
matched in 89/167 families, up from 78. Across 30 native paths the sample
now has 21,206 matches, 8,854 unavailable or errored inputs and zero
differences among returned traces. The standalone verifier matched 637
runs, 22,058 callbacks and 198 independent replays. It skipped 102 runs.
All 27 Zig tests passed.

The [list campaigns](properties/README.md#zig-variable-list-reduction)
use hegeltest 0.6.1 and libhegel 0.53.8. They exercise deletion at the
minimum size, duplicate attempts, redistribution, forced continuations
and changed predicates. Differential evidence covers zero-based integer
ranges and list minima through two. General nested shrinking, arbitrary
precision beyond i128 and the skipped corpus remain open.

## Clojure vectors and finite maps

At 0508b4d both Clojure paths matched 576/1,002 matrix cases and six
of six in 96/167 families, up from 80. The C++ adaptation matched
630/1,002 cases and six of six in 105/167 families, up from 103.
The 30 native paths now share 75 complete families in this sample.
Across all paths there are 21,410 matches, 8,650 unavailable or errored
inputs and zero differences in returned traces.

On Clojure 1.12.6 and OpenJDK 21.0.13 both paths passed 376 assertions
and five selected upstream tests each. Each matched 637 frozen runs,
22,058 callbacks and 198 replays, skipping 102 runs. The adapted C++
build with g++ 14.2.0 passed 18 selected upstream cases plus local tests
and matched 669 runs, 23,082 callbacks and 198 replays, skipping 70 runs.
Both frontend pairs share their respective language's engine.

The [fresh and historical campaigns](properties/README.md#clojure-vectors-and-finite-maps)
use hegeltest 0.6.1 and libhegel 0.53.8. The dictionary comparison
covers finite distinct string keys and Boolean values. General key
generators, nested shrinking and the skipped corpus remain open.

## Required integer lists and repeated deletions

Haskell (GHC 9.12.2) and SBCL 2.5.2 now cover fixed pairs and variable
lists with sum predicates. Each moved from 82 to 96 complete families,
matching 576 of 1,002 scored inputs. Each frozen verifier matched 637
runs, 22,058 callbacks and 198 replays, skipping 102 runs. Haskell passed
30 tests. SBCL passed its native assertions. The refreshed 30-path matrix
has 21,578 matches and 8,482 errors or unavailable results, with no
returned differences. All paths match six inputs each in 75 families.

[Supplementary checks](properties/README.md#required-list-elements-and-repeated-choices)
expose differences beyond this score. After the fixes through 25a844f,
nine paths matched all 90 required-list histories, replays and changed
thresholds. The checks include Racket 8.16, Go 1.26.12, Zig 0.14.1,
both Clojure 1.12.6 paths and both Python paths. Zig passed 29 native
tests, Python passed 42 and each Clojure path passed 396 assertions.
Zig can still encode large failure blobs differently.

On 26 of these inputs across all 30 paths, 128 returned traces still
differed and 390 attempts produced worker errors or unsupported responses.
See [F159](docs/findings.json) for the minimized examples. The new
campaign covers integer sums with a single sufficient nonzero value.
Larger minima, other predicates and nested reductions need further checks.

## Required lists across native frontends

At 73bc118 all nine updated workers passed the [139-case check](properties/README.md#checking-the-saved-list-regressions),
including 139 independent failure replays and 139 raised thresholds
apiece. The [saved campaigns](properties/reports/list-minima-matrix.json)
give a common 75-case comparison across all 30 workers. Eighteen workers
matched every trace. The other twelve produced 900 errors in total. The
[findings](docs/findings.json) distinguish the missing confirmation calls
in F160 from the interrupted deletion probes in F159.

| Workers | Tested runtime | Frozen runs per worker | Callbacks | Replays | Skipped |
| --- | --- | ---: | ---: | ---: | ---: |
| Ruby engine and adapted meganemura | Ruby 3.4.6 | 763 | 26,554 | 220 | 0 |
| Julia | 1.11.9 | 739 | 25,261 | 198 | 0 |
| Nim | 2.2.4 | 739 | 25,261 | 198 | 0 |
| C# and F# | .NET 8.0.34 | 739 | 25,261 | 198 | 0 |
| Erlang | OTP 28.5.0.9 | 637 | 22,058 | 198 | 102 |
| Both Elixir paths | 1.19.7 on OTP 28.5.0.9 | 637 | 22,058 | 198 | 102 |

Ruby includes additional selected files in its verifier. These totals
describe different frozen selections. The ranked sample uses the same
1,002 inputs for each worker. Refreshing those nine rows left the scores
unchanged. The extra histories exposed behavior outside that sample.

## Multiple contributions to a list sum

The [111 saved examples](properties/reports/list-minima-matrix.json)
at f6c2824 include the 75 previously checked programs and reductions plus
36 [higher thresholds](properties/README.md#sums-requiring-several-nonzero-elements).
**26 workers matched all 111 full histories** (2,886 matches).
Lean, Odin and both Swift paths returned unsupported for each run (444
responses). Each of those four workers independently replayed 109 failures
and reported passing callbacks on 109 raised thresholds. The other two
cases did not fail. The replay-only result is separate from full generation.

| Updated path | Environment | Frozen runs | Calls | Replays | Skips |
| --- | --- | ---: | ---: | ---: | ---: |
| C++ | g++ 14.2.0 | 739 | 25,261 | 198 | 0 |
| C++ adaptation | g++ 14.2.0 | 669 | 23,082 | 198 | 70 |
| Java | OpenJDK 21.0.13 | 739 | 25,261 | 198 | 0 |
| TypeScript | Node 24.22.3, TypeScript 5.9.3 | 739 | 25,261 | 198 | 0 |
| OCaml, each path | 5.3.0 | 637 | 22,058 | 198 | 102 |
| Rust, each path | rustc 1.100.1 | 643 | 22,250 | 198 | 96 |
| Nim | 2.2.4 | 739 | 25,261 | 198 | 0 |
| Lean | 4.37.1 | 573 | 19,447 | 134 | 166 |

The first eight worker paths each matched 667 histories including 495
independent replays and 495 changed thresholds. The 36 higher thresholds
exposed a [Nim redistribution discrepancy](properties/reports/nim-redistribution-before.json).
Nim now matches all 36 histories and 34 replays and threshold changes.
All 26 list-capable paths matched the separate one-case reduction and
its replay and raised threshold. Lean additionally passed 2,560 generated
cases and one reduction from the six historical reports in its
[guide](implementations/lean/README.md), with 464 independent replays and
464 changed predicates. The 1,002 ranked inputs were rerun for all ten
updated workers, with no change to their scores. General collection
shrinking, arbitrary predicates and the unsupported paths remain open.

## List shrinking and counted mutations at df16452

The [ranked matrix](properties/reports/matrix.json) has **22,004 matches**
and 8,056 errors or unavailable results across 30,060 trials. No completed
response differed. All 30 paths passed six cases in each of 89 common
families, up from 75. Each of the five updated workers passed 637 frozen
runs, 22,058 callbacks and 198 replays, skipping 102 runs.

| Worker | Toolchain | Complete families out of 167 | Newly matched inputs |
| --- | --- | ---: | ---: |
| Lean | 4.37.1 | 114 | 84 |
| Odin | dev-2026-08-nightly 902106f | 108 | 66 |
| Swift, nassersala | 6.4.2 | 107 | 84 |
| Swift, Semantical | 6.4.2 | 107 | 84 |
| Zig | 0.14.1 | 107 | 108 |

All 30 workers matched the [111 list histories](properties/reports/list-minima-matrix.json).
Each of the four newly supported paths also matched 528 generated sum
programs. Across these 639 cases each passed 465 independent replays
and 465 changed thresholds. Both Swift frontends use one Swift engine.
Zig gained 18 counted families including sized draws. See
[the reproduction commands](properties/README.md#counted-mutations-and-list-pass-order).

A new [49-input campaign](https://github.com/yrashk/aufheben/blob/3865469/properties/reports/list-multiple-high-matrix.json)
exposed the same three differences on every worker at this revision.
Two came from 48 fresh programs and one is a reduction. All 30 workers
matched the other 46 histories. The ranked sample misses this scheduling
problem. None of these finite samples establish general conformance.

## Post-deletion pass order at 1af9d12

The [original run](https://github.com/yrashk/aufheben/blob/3865469/properties/reports/list-multiple-high-matrix.json)
preserves the pre-fix results. The [new run](https://github.com/yrashk/aufheben/blob/5b28125/properties/reports/list-multiple-high-matrix.json)
uses the same inputs. Go 1.26.12 and Racket 8.16 each match all 49.
Each matched 840 cases in a wider recheck and another 40 fresh programs.
Together those checks include 612 replays and 612 changed predicates per
path. Both still match 1,002 of 1,002 ranked cases. The 49 harder
histories remain outside the ranking.

Go's native tests and Racket's standalone checks passed the shared
739-run corpus with 25,261 callbacks and 198 failure replays. Racket's
script also compared 24 clone runs with 1,293 callbacks and 22 replays.
See [commands and versions](properties/README.md#list-order-checks-after-the-scheduler-change).

The remaining 28 paths each matched 46 of 49 histories. They still
diverge on the same two generated cases and one reduced witness.

## List passes and strict replay

At 58920ff, seven updated paths joined Go and Racket in matching
all 49 F163 histories. Both Python paths, both Ruby paths, Julia and
Nim each still matched 1,002 ranked inputs. Zig matched 649, including
107 complete families. The published ranking stayed the same. The
[expanded 114-input report](https://github.com/yrashk/aufheben/blob/0ccf69a/properties/reports/list-multiple-high-matrix.json)
records all 30 paths on the same programs. Each matched 65 additional
histories requiring optional elements. In total 3,357 of 3,420
histories matched. The 63 differences are the same three F163
examples on 21 paths. No worker returned an error on this generation run.

| Engine | Toolchain | Native tests or assertions | Shared corpus runs | Shared corpus skips |
| --- | --- | ---: | ---: | ---: |
| Python | CPython 3.12.14 | 43 | 739 | 0 |
| Ruby | CRuby 3.4.6 | 136 | 739 | 0 |
| Julia | 1.11.9 | 2,101 | 739 | 0 |
| Nim | 2.2.4 | [Standalone checks](implementations/nim/tests/check.nim) | 739 | 0 |
| Zig | 0.14.1 | 33 | 637 | 102 |

The [strict replay check](properties/README.md#strict-list-replay-after-a-threshold-change)
uses the 55 failures from those 114 inputs. All paths reproduced all 55
failures. The [initial run](properties/reports/list-replay-before.json)
returned full passing events on 12 paths after raising the threshold.
The [recheck](properties/reports/list-replay-after.json) at 11adfda
raised that to 20 paths. All eight updated workers passed the seven
focused tape checks. Both C++, OCaml and Rust paths, C#, F#, Java and
TypeScript then reported non-reproduction without exposing the passing
event. These 550 missing callbacks are separate from the 63 generation
differences. General scheduling and stochastic pass retries remain open.

## List callbacks after changing or removing the predicate

At 3015753, [all 30 worker paths](properties/reports/list-replay-current.json)
matched all 55 original failure replays and all 55 raised thresholds,
including the final event, exact choices and consumed tape. Each also
passed the seven targeted checks. This gives 3,510 comparisons. The
remaining 59 programs had no failure tape. The public reproduction
APIs still require a failure.

The seven checks include F165. When the list threshold was removed,
12 workers had silently switched to an unconditional failure. Those
paths were Odin, Zig, Erlang, both Elixir paths, both Clojure paths,
Haskell, Lean, SBCL and both Swift paths. They now reject that request.
A successful raised threshold must return evidence of the callback even
in the combined generation and replay check.

| Updated engine | Environment | Frozen runs per path | Replays | Skips |
| --- | --- | ---: | ---: | ---: |
| C++ | g++ 14.2.0 | 739 | 198 | 0 |
| C++ adaptation | g++ 14.2.0 | 669 | 198 | 70 |
| C# and F# | .NET 8.0.34 | 739 | 198 | 0 |
| Java | OpenJDK 21.0.13 | 739 | 198 | 0 |
| TypeScript | Node 24.22.3, TypeScript 5.9.3 | 739 | 198 | 0 |
| Rust, both paths | rustc 1.100.1 | 643 | 198 | 96 |
| OCaml, both paths | 5.3.0 | 637 | 198 | 102 |
| Erlang | OTP 28 | 637 | 198 | 102 |
| Odin | dev-2026-08-nightly 902106f | 637 | 198 | 102 |
| Zig | 0.14.1 | 637 | 198 | 102 |

The additional replay checks used Clojure 1.12.6, Elixir 1.19.7,
GHC 9.12.2, Lean 4.37.1, SBCL 2.5.2 and Swift 6.4.2. The
[commands](properties/README.md#checking-list-callbacks-across-workers)
use CPython 3.12.14, hegeltest 0.6.1 and libhegel 0.53.8 for the oracle.

A wider check found a C++ regression in fab5a51. A fixed pair has no
continuation flags to delete. Running the variable block deletion pass
added interrupted callbacks and left only two matches out of six on each
of the two ranked pair families. At 784fccb both C++ paths matched all
115 saved pair cases and 33 independent replays, including raised
threshold controls. Both ranked families returned to six matches on
each frontend. Rerunning all 1,002 ranked inputs on the 22 changed
paths left the aggregate at 22,004 matches, 8,056 error or unsupported
responses and zero returned differences. Only 89 of 167 families
matched all six ranked inputs across all 30 paths.

In the [114-input generation report](https://github.com/yrashk/aufheben/blob/6e41fb2/properties/reports/list-multiple-high-matrix.json)
at 784fccb, 21 paths matched every history, up from nine. There were
3,393 matches, 27 differences and no errors. Both Clojure paths, both
Elixir paths, Haskell, Lean, SBCL and both Swift paths each diverged on
the same three F163 histories. All paths matched all 65 cases requiring
optional elements. The separate fixed-pair replay check matched all
33 original failures and all 33 changed predicates on all 30 paths.

The [fresh run](properties/README.md#checking-list-callbacks-across-workers)
matched 104 generated histories, 61 independent failure replays and 61
changed predicates on each of 12 paths. The programs use integer sums
over bounded lists. General predicates, nested reductions and randomized
pass scheduling remain open.

## List pass ordering across the remaining nine paths

At 48b4cbb the remaining nine paths replaced fixed priorities with a
stable ordering based on the progress of each pass. Each matched all
229 historical inputs, including 114 variable lists and 115 fixed
pairs. The full comparison includes 208 generated programs, one
reduction and 20 witnesses. Each worker matched 88 independent failure
replays and the exact passing callbacks and consumed tapes on 88
raised thresholds.

| Engine | Environment | Native checks | Worker paths |
| --- | --- | --- | ---: |
| Clojure | 1.12.6, OpenJDK 21.0.13 | 18 tests and 400 assertions per path | 2 |
| Elixir | 1.19.7 on OTP 28.5.0.9 | 21 tests and 33 adaptation tests | 2 |
| Common Lisp | SBCL 2.5.2 | [Native assertions](implementations/sbcl/tests.lisp) | 1 |
| Haskell | GHC 9.12.2 | 31 tests | 1 |
| Lean | 4.37.1 | [Native checks](implementations/lean/Tests.lean) | 1 |
| Swift | 6.4.2 | 17 shared tests, 10 Nassersala and 12 Semantical tests | 2 |

Each path matched 637 frozen runs, 22,058 callbacks and 198 failure
replays. Each skipped 102 unsupported runs. Rerunning the ranked
1,002 programs on each of these paths changed no ranked scores.
The [new seeds](properties/README.md#list-bounds-around-powers-of-two)
1451930 and 1451931 exercised 88 more programs on the nine paths plus
Go and Racket. Every path matched every history and all 49 independent
replays and 49 changed thresholds.

The [combined report](properties/reports/list-multiple-high-matrix.json)
now records 3,420 matching histories across all 30 paths, up from
3,393 at 784fccb. The Pages tests verify that the report covers every
ranked worker, that the input hashes match and that all 114 histories
match on every path. These finite comparisons cover bounded list sums.
They do not establish complete shrinking behavior for nested collections
or arbitrary predicates.

Using hegeltest 0.6.1 and libhegel 0.53.8, all 30 workers built at
48b4cbb also matched the [36 programs near powers of two](properties/reports/list-minima-seams.json)
from seed 1451932. The [full comparison](properties/README.md#list-bounds-around-powers-of-two)
found zero differences across 1,080 histories, 960 independent replays
and 960 changed predicates. Four programs per path exhausted their
valid budgets without a failure. The reference produced 10,045
callbacks, including 217 accepted changes.

## Recursive generation and failure replay

At 100add7 both Clojure paths, both Elixir paths, Erlang and SBCL
matched all 604 saved tree histories per path. Each passed 643 frozen
runs with 22,250 callbacks and 198 failure replays. Each still lacked
96 frozen runs. All six gained four complete tree families, bringing
each to 100 of 167 in the [ranked sample](properties/reports/matrix.json).
Across 30 paths that sample now has 22,148 matches, 7,912 errors or
unsupported runs and zero completed differences. All paths match
89 families.

With hegeltest 0.6.1 and libhegel 0.53.8, the [generation comparison](properties/reports/tree-generation-matrix.json)
matched 109 histories on each of 21 paths (2,289 comparisons). The
oracle now checks branch probabilities again after a leaf overflow.
The deliberate forced-flag change was detectable even when both draws
were identical. See [inputs, reduction and commands](properties/README.md#recursive-failure-replay).

With workers at eafedc6, the separate replay check passed 96 programs
per path, including raw and compressed tapes and rejection of missing
final decisions. Those 2,016 comparisons force a failure with budget
one and shrinking disabled. General recursive shrinking remains open.
The C++ adaptation, both OCaml and Swift paths, Haskell, Lean, Odin
and Zig still lack this tree coverage.

## Adapted C++ tree and value coverage

At 6854be2 with GCC 14.2.0, hegeltest 0.6.1 and libhegel 0.53.8,
the adapted C++ verifier checked all 739 frozen runs, 25,261 callbacks
and 198 failure replays. The [ranked sample](properties/reports/matrix.json)
went from 105 to 123 complete families for this path. Its remaining
264 unsupported examples cover counted, sized and cloned draws.
Across 30 paths there are 22,256 matches and 7,804 errors or unsupported
examples with zero completed differences.

The adaptation matched 763 tree histories and 96 failure replay probes.
The [mapping regression](properties/reports/cpp-tree-map-matrix.json)
matched on 22 paths across 50 inputs each. Both C++ frontends matched
[2,757 value histories each](properties/reports/cpp-values-matrix.json).
They share a native engine. The frozen corpus covers a smaller surface
than the ranked sample. See [commands and limits](properties/README.md#adapted-c-tree-and-value-checks).

## OCaml tree generation and replay

At cfcf3fd with OCaml 5.3.0, Dune 3.25.0, hegeltest 0.6.1 and
libhegel 0.53.8, both frontends passed their native suites. Each verified
643 frozen runs, 22,250 callbacks and 198 failure replays, skipping
96 runs. Each matched [989 tree histories](properties/reports/ocaml-tree-history.json)
and passed 117 list replay checks including changed thresholds.
Both now match 100 of 167 [ranked families](properties/reports/matrix.json).
The 30 paths together matched 22,304 cases, with 7,756 unsupported
or errored cases and zero completed differences.

The [fresh and regression campaign](properties/reports/ocaml-tree-matrix.json)
matched 226 histories on each of 24 paths, or 5,424 comparisons.
The same paths passed 4,608 separate budget-one replay checks across
192 programs. The oracle now checks fresh retry decisions independently
of the recorded marker for the first ten callbacks. See the
[commands and negative controls](properties/README.md#ocaml-tree-spans).

The two OCaml frontends share an engine. These checks cover binary
trees and replay of unconditional failures. General recursive shrinking
remains open. Haskell, Lean, Odin, both Swift frontends and Zig still
lack the four tree families.

## Haskell, Swift and forced replay decisions

With GHC 9.12.2 and Swift 6.4.2, the Haskell frontend and both Swift
adaptations each matched 643 frozen runs, 22,250 callbacks and 198
failure replays, with 96 unsupported runs. Native tests passed in Haskell
(34), the shared Swift engine (17), Nassersala (11) and Semantical (13).
Each frontend also passed 117 separate list checks, including changed
thresholds, and matched [989 historical tree inputs](properties/reports/tree-native-history.json).
Swift's paths share one engine.

The [ranked matrix](properties/reports/matrix.json) gained four complete
families for each path. Haskell now matches 100 of 167 families and
each Swift frontend matches 111. Across all paths there are 22,376
matches, 7,684 unsupported or errored cases and no completed differences.
Lean, Odin and Zig still lack the four recursive tree families.

With hegeltest 0.6.1 and libhegel 0.53.8, two independent seeds gave
[256 varied-budget inputs](properties/reports/tree-native-matrix.json).
The [focused controls](properties/README.md#forced-decisions-in-tree-replay)
correct the earlier assumption that a truncated terminal marker always
invalidates a replay. When two retries have already completed, the third
stop is forced. The reference returns the final leaf even if the marker
is missing or has the wrong type. The observer exposes the replayed
value or rejection. We independently check the returned worker trace
and reconstructed tape, including forced status. This result applies
to the tested binary trees. Other generators and general recursive
shrinking require separate evidence.

At 0ed29a2 all 27 tree-capable paths passed the same eleven controls.
The [initial run](properties/reports/tree-markers-before.json) matched
162 of 297 probes. The [corrected run](properties/reports/tree-markers-current.json)
matched all 297. The same paths passed 3,456 separate replay checks
using the 128 Haskell campaign inputs with shrinking disabled.
Rechecking all 6,912 varied-budget generation histories after the
fixes produced the same results as before, with all histories matched.

### Signed tree leaves across all 30 paths

At 4072eda, Lean 4.37.1, Odin dev-2026-08-nightly 902106f and Zig
0.14.1 matched all six ranked examples in each of the four bounded
binary tree families. Their totals reached 118, 112 and 111 of 167
respectively. Each also matched 1,245 saved tree examples. Across
all 30 paths, 93 families matched in full. Of 30,060 ranked comparisons,
22,448 matched and 7,612 were unsupported or errored. No completed
comparison differed.

The [supplemental checks](properties/README.md#signed-integer-leaves-in-binary-trees)
against hegeltest 0.6.1 and libhegel 0.53.8 exposed a serialization bug
in the adapted C++ worker. After the fix all 30 paths matched 466
generation examples each, including the reduced pair of minimum signed
integers. All 1,950 signed replay checks and 330 forced-decision probes
passed. These experiments cover bounded binary trees, with a single
failing draw per replay input. They leave general recursive shrinking,
other tree shapes and arbitrary-precision leaf ranges open.

### Signed scalar ranges across the 128-bit boundary

At 6b72ed2, both Swift 6.4.2 paths, Zig 0.14.1 and Odin
dev-2026-08-nightly 902106f matched 708 of 1,002 ranked inputs each
(118 complete families). Rechecking these paths with hegeltest 0.6.1
and libhegel 0.53.8 added 136 matches. Across all 30 paths the
[matrix](properties/reports/matrix.json) now has 22,584 matches, 7,476
unsupported or errored inputs and no differences on completed traces.
All 30 paths matched all six examples for 100 of the 167 properties,
including seven wide integer families.

This evidence concerns scalar choices. Zig uses signed 1,088-bit
integers and supports compressed bodies up to 146 bytes. Swift and
Odin can represent larger individual integers. The reducers translate
one-sided windows to bounded distances. General large-span shrinking
and wide values nested inside other generators remain open.

### Property 168 and strict scalar replay

The [signed-cardinality property](properties/README.md#signed-cardinality-and-integer-replay)
adds six inputs to the previous sample. Rebuilding all 30 paths against
the expanded matrix preserved the earlier 1,002 programs, seeds, budgets
and per-family outcome counts. All 30 matched all six new examples.
The matrix covers 30,240 comparisons with 22,764 matches, 7,476 unsupported
or errored requests and zero completed trace differences. All 30 paths
matched 101 of 168 families in full. The worker revision b029e11 already
contains the generator as a supplemental family. The matrix uses its
new catalog registration for the expanded run.

The 30 paths matched 16,410 generation comparisons, including repeated
inputs and three reductions. Odin, Zig and both Swift paths matched
another 4,488 historical examples. The original 77 failures and
77 changed predicates per worker each matched on all paths after
18 worker paths began returning the complete passing event. The
[declared suffix check](properties/README.md#declared-records-after-a-wide-scalar)
added 58 raw and compressed variants per path. Zig and SBCL initially
missed eight each. All 1,740 checks matched after correction.
The [19 unmodified bindings](baselines/README.md#two-integers-across-the-signed-limit)
were measured separately. Their adapters and core versions differ.

### Counted sequences on six more native paths

At 5258daa the Clojure and Elixir pairs, Erlang and SBCL each matched
714 of 1,008 ranked programs, up from 606. Each reached 119 of 168
families. The 648 additional matches bring the total to 23,412 of
30,240, with 6,828 unsupported or errored inputs and zero completed
trace differences. The six workers were tested with Clojure 1.12.6
on OpenJDK 21.0.13, Elixir 1.19.7, OTP 28.5.0.9 and SBCL 2.5.2.
The remaining eleven paths without full counted coverage are the two
C++ paths, C#, F#, Haskell, Java, both OCaml paths, both Rust paths
and TypeScript.

At d302341, the [joint campaign](properties/README.md#counted-draws-and-replay)
matched all 11,115 generation comparisons across the 19 paths. On each
path the 128 unshrunk tapes supplied 1,799 checks and the 64 shrunk tapes
supplied 975, including repeated historical controls. All 52,706 replay
checks passed. All 1,216 complete shrink histories matched. The separate
one-case campaign supplied 76 failures per path. All original replays
and changed predicates matched.

The positive-minimum reducers target a single counted draw with an
upper bound through ten. Zero minima were tested through 65. Shrinking
a property that depends on arbitrary element values or multiple counted
draws remains open. The ranked sample still has 101 families matched by
every path. See F175 and F176 for the grouped reductions, changed
predicates and the distinction between passing and missing predicates.


### TypeScript counted draws at afd7135

TypeScript on Node 24.22.3 matched 142 of 168 families, up from 124.
Its 852 matches include all 108 ranked counted cases. The matrix now
has 23,520 matches and 6,720 unsupported or errored cases, with no
completed differences. Both C++ paths, C#, F#, Haskell, Java, both OCaml
paths and both Rust paths still lack counted coverage.

All 136 native tests passed. The [counted tests](implementations/typescript/tests/counted.test.ts)
exercise the public callback and failure replay, including the seed 16
regression. The worker matched all 64 saved histories, 975 checks on
shrunk tapes and 1,799 checks on unshrunk tapes. The reducer discovers
the minimum by executing the callback. The count-only and maximum
restrictions above still apply.


The [expanded campaign](properties/README.md#counted-draws-and-replay)
includes 288 new entries at seed 1452019. Across the 20 paths, all
17,460 generation comparisons matched. Each path reproduced 490 failures
and returned the complete passing event after the predicate changed.
The other 383 entries had no failure tape. The standalone TypeScript
verifier matched 739 runs, 25,261 calls and 198 failure replays. The
26 remaining TypeScript gaps in this sample concern cloned streams.

### Rust counted draws and scalar replay

At 90e1e62 the independent Rust engine added a counted sequence to
both the from-scratch API and its native adaptation. With rustc 1.100.1,
33 tests passed on the first path and 30 on the second. Each standalone
verifier matched 643 runs, 22,250 callbacks and 198 additional failure
replays. Each skipped 96 runs. Both paths also matched the 64 saved
histories, 975 shrunk tape checks and 1,799 unshrunk tape checks.

The [counted campaign](properties/README.md#counted-draws-and-replay)
adds 216 cases from seed 1452027. Each of 22 paths matched 630 failure
replays and 630 changed predicates. The other 459 entries supplied no
failure tape. These checks cover count-only predicates, with positive
minima tested through ten and zero minima through maximum 65.

The ranked update at 185420b reran the Rust and OCaml pairs and Haskell.
Both Rust workers now match 119 of 168 families, up from 101. Haskell
and both OCaml frontends match 101 each. The total is 23,736 matches
out of 30,240, with 6,504 unsupported or errored cases and no completed
differences. Both C++ paths, C#, F#, Java, Haskell and both OCaml paths
still lack counted draws. See F177 for a separate replay discrepancy
that the generation scores cannot detect.

The 22 counted paths matched all 23,958 generation comparisons over
1,089 entries, including 1,086 distinct inputs. The two Rust workers
were built with incremental compilation and debug information disabled.

At 37b491c, [scalar predicate checks](properties/README.md#scalar-predicates-on-the-same-tape)
verified all 30 passing affine events on the one-integer tape, up from
16. All paths rejected both missing predicates. Across four affine
families at seed 1452029, all 2,880 generation comparisons matched.
Each path reproduced 62 failures and 62 passing changes. The other
34 programs produced no failure tape. The workers expose extra
information for comparison. Public runners retain their usual
failure reproduction behavior. These results do not cover arbitrary
user functions or all combinations of affine bounds and filters.

### Counted draws across all 30 paths and IP addresses across 20

At 1e3a5e4 both C++ frontends, both OCaml frontends, C#, F#, Haskell
and Java gained all 18 counted families. The [joint comparison](properties/README.md#counted-draws-and-replay)
uses hegeltest 0.6.1 and libhegel 0.53.8. All 39,150 generation
comparisons matched. Each worker also matched 765 strict failure
replays and 765 changed predicates. Checks reconstruct the raw choices
even for interrupted draws and test the minimum for shrunk zero-based
count predicates. The eight new paths also matched 64 historical traces,
975 shrunk and 1,799 unshrunk replay checks each.

At c05e636 both OCaml frontends, both Rust frontends, Haskell and
SBCL gained four IP and UUID families. [F178](https://yrashk.com/aufheben/findings.html#F178)
records two initial mutation discrepancies. All 15,480 comparisons
in the [address campaign](properties/README.md#addresses-and-uuid-components)
matched after the fixes. Each of these six standalone verifiers
completed 679 runs, 23,402 callbacks and 198 additional replays,
skipping 60 runs. Both C++ paths, C#, F# and Java completed 739
runs, 25,261 callbacks and 198 replays each with no skips.

The [ranked sample](properties/reports/matrix.json) has 24,744 matches,
5,496 worker errors or unsupported cases and zero returned differences.
All 30 paths match 119 families. Eight paths match all 168 sampled
families. The gaps span 26 clone families on 22 paths, 19 byte, text
and float families on 16 paths and four IP and UUID families on ten
paths. Neither the sample nor the replay campaigns establish general
conformance.

### IP addresses and UUIDs across all 30 paths

At 664e141 the two Clojure, two Elixir and two Swift frontends plus
Erlang, Lean, Odin and Zig gained four families each. All ten matched
738 of 1,008 ranked programs and 679 frozen runs with 23,402 callbacks,
198 replays and 60 skips each. See [the generation campaign](properties/README.md#addresses-and-uuid-components)
for 35,760 comparisons with zero differences and the seven reductions.
The Clojure reduction for F179 preserves the version 1 UUID failure.

The ranked matrix now has 24,984 matches and 5,256 errors or unsupported
cases. All 30 paths match 123 of the 168 sampled families. Six paths
match 142 and eight match all 168. Remaining gaps cover 26 clone
families on 22 paths and 19 byte, text and floating-point families
on 16 paths. These generation scores do not measure independent replay.

### Independent replay for IP and UUID failures

At 664e141 only 14 of 30 paths accepted all 289 unshrunk failure
probes. The other 16 matched none. At dbd2d4c all 8,670 worker and
program combinations passed. The [replay check](properties/README.md#ip-and-uuid-failure-replay)
requires the exact raw choices, both envelopes and rejection of an
incomplete tape. The post-fix generation comparison at dbd2d4c matched
all 35,760 cases again. See [F180](https://yrashk.com/aufheben/findings.html#F180)
for the individual results. These unconditional failure callbacks do
not establish general address shrinking or changed-predicate support.

The separate [boundary check](properties/README.md#special-network-replay-bounds)
at dbd2d4c also passed 1,320 last-host replays and 1,320 invalid-offset
controls across all 24 special IPv4 networks and all 20 IPv6 networks.
The largest offset used 121 bits.

### Byte and text generation and independent replay

At 68b535c, 16 paths gained ten sampled families each. The
[portable matrix](properties/reports/matrix.json) records 25,944 matches,
4,296 errors or unsupported inputs and zero returned trace differences
across 30,240 inputs. Sixteen paths match 133 of 168 families, six match
142 and eight match 168. Remaining gaps include nine float families on
16 paths and 26 clone families on 22 paths. Experimental ports without
a worker are excluded from these counts.

The [joint generation check](properties/reports/sized-joint-matrix.json)
covers 1,522 histories per path, including two minimized regressions.
Haskell initially duplicated an ASCII digit in overlapping intervals.
The older Nim witness diverged only on callback 36. See
[F181](https://yrashk.com/aufheben/findings.html#F181) and the
[commands and oracle versions](properties/README.md#bytes-unicode-and-filtered-characters).
At 68b535c only six paths passed every independent failure replay.
Six more passed the nine empty-alphabet probes and 18 passed none.

At 985d98a all 30 paths matched all 45,660 generation comparisons and
9,600 independent replay probes. Each path rejected 311 shortened tapes.
The nine cases without choices had no field to remove. See
[F182](https://yrashk.com/aufheben/findings.html#F182) for results by
path. These probes use unconditional failures with shrinking disabled.

### Float widths, replay and changed bounds

At b66a736 both Rust frontends matched nine additional float families.
Across 30 paths the ranked sample has 26,052 exact matches, 4,188 errors
or unsupported inputs and no returned trace differences. Fourteen paths
match 133 families, eight match 142 and eight match all 168. The nine
float families remain open on 14 paths and 26 clone families on 22 paths.

The [supplemental comparison](properties/README.md#floating-point-generation-and-standalone-replay)
covers 16 float-capable paths. Each matched 2,169 histories, including
nine reductions, for 34,704 comparisons. Initially only the two Rust
paths accepted all 864 standalone replay probes. At 3c480e6 all 16
passed, for 13,824 matches. All 576 injected boundary choices reproduced
and the corresponding 576 changed-domain controls were rejected. These
checks cover unconditional failure replay. General float shrinking and
broader frontend API compatibility remain open.

The [Rust adaptation](implementations/rust/adapted/examples/README.md#public-float-generators)
also passed the pinned float test macro for both widths, 24 tests in
total. After adding builder flags, each Rust path again matched 739
frozen runs, 25,261 callbacks, 198 failure replays, 2,169 float histories,
864 replay probes and 36 boundary pairs. With the same two workers,
repeating the [mixed campaign](properties/README.md#floating-point-generation-and-standalone-replay)
with `--seed 1452071 --cases 128` yielded 133 matches per path including
five fixed probes, with 17 raw and 116 compressed tapes. These worker
counts measure the shared engine. The builder has its own native tests.

### Seven additional float paths

At ff5550d, both Clojure frontends, both OCaml frontends, both Swift
frontends and Zig gained nine sampled families apiece. They matched 852
of 1,008 comparisons each. Across all 30 paths that brings the ranked
sample to 26,430 matches, 3,810 errors or unsupported cases and no
returned trace differences. Eight paths matched all 168 families,
15 matched 142 and seven matched 133. The outstanding families in
that snapshot are the nine float families on seven paths and 26 clone
families on 22 paths.

Each of the seven additions passed 864 independent replay probes and
36 boundary pairs, for 6,048 replays and 252 boundary pairs. Each
also verified all 739 frozen runs, 25,261 callbacks and 198 replays
without skips. The Clojure checks ran on OpenJDK 21.0.13. Both
frontends share the raw choice sampler and each passed 28 native tests
with 473 assertions. See the [campaign commands](properties/README.md#extending-the-floating-point-comparison-to-23-paths).

The [expanded float comparison](properties/reports/float-expanded-matrix.json)
matched 3,465 histories on each of 23 frontend paths, or 79,695 comparisons.
The 69 mixed programs at seed 1452085 passed on both Clojure, OCaml and
Swift paths. Zig rejected a two-field float and Boolean tuple. At a9ec221
it passed the same 69 programs and 262 more in the [Zig campaigns](implementations/zig/examples/README.md#mixed-primitive-tuples).
The [decimal endpoint check](properties/README.md#binary64-endpoint-sweep)
also includes SBCL and the two reductions from its decimal parser bug.

### Nine float families on all 30 measured paths

At cda19da, Odin, Erlang, SBCL and both Elixir workers each matched
[5,300 histories](properties/reports/float-five-matrix.json). At b9273d0,
Lean and Haskell each matched [5,878 histories](properties/reports/float-final-matrix.json).
Each of these seven paths also passed 864 independent replay probes,
36 changed-bound pairs and the 739 frozen histories with 198 failure
replays. The [campaign commands](properties/README.md#completing-the-nine-sampled-float-families)
identify the input sets. F186 and F187 describe signed-zero and NaN
regressions, including the reduced cases.

All 30 paths now match the nine sampled float families. The ranked
sample has 26,808 matches and 3,432 errors or unsupported cases, with
no returned trace differences. Eight paths matched 168 families and
22 matched 142. The remaining 26 families in this snapshot exercise
cloned streams. This is a finite sample. General float shrinking,
the full public APIs and unmeasured behaviors remain open.

### Cloned streams, Blood and V

At 1c68025 both Clojure, OCaml, Rust and Swift paths matched the 26
sampled clone families. In the [separate cross-check](properties/README.md#nested-integer-streams-on-eight-more-frontend-paths),
six paths matched all 1,561 histories. Both Rust paths differed on the
same interleaved program, input 1,214 counting from zero. All eight
matched 13 historical reductions, including 11 failure replays and
their changed predicates.

After 6739c38 restored the generator span around repeated integer
draws, both Rust paths matched [all 1,561 histories](properties/reports/clone-rust-recheck-matrix.json)
and [141 focused cases](properties/reports/rust-interleaved-matrix.json),
including a reduction and 128 fresh interleaved programs.

At 77dcc4a, [Blood and V](properties/README.md#blood-and-v) joined the
ranked sample as independent native implementations. The frozen
verifiers and the ranked sample have different inputs and denominators.

| Path | Matched families of 168 | Ranked inputs of 1,008 | Frozen histories of 739 | Frozen skips | Failure replays |
| --- | ---: | ---: | ---: | ---: | ---: |
| Blood 0.0.19 | 21 | 134 | 330 | 409 | 126 |
| V 0.5.3 | 54 | 332 | 544 | 195 | 134 |

Blood supports signed 64-bit and Boolean draws with scalar tape replay.
General failure generation and shrinking remain open. V includes scalar
shrinking, affine mapping and a subset of collections. Neither has
arbitrary-size integers, floats or cloned streams. The 32-path sample
records 28,522 matches, 3,734 errors or unsupported requests and zero
differences among returned traces. Sixteen paths match all 168 sampled
families. The supplemental Rust discrepancy illustrates why that finite
result cannot establish full compatibility.

### Scalar shrinking, sized draws and child streams at 03c8e9f

| Native path | Complete sampled families of 168 | Matched inputs of 1,008 | Frozen histories | Frozen skips | Independent frozen replays |
| --- | ---: | ---: | ---: | ---: | ---: |
| Blood 0.0.19 | 42 | 260 | 464 | 275 | 134 |
| V 0.5.3 | 64 | 392 | 572 | 167 | 134 |
| Java 21 | 151 | 906 | 739 | 0 | 198 |
| TypeScript on Node 24.22.3 | 168 | 1,008 | 763 | 0 | 220 |

TypeScript includes 24 extra child-stream fixtures. The other three
paths ran the base 739 histories. In the ranked sample 17 paths now
match every input, twelve match 142 families, and the other three
appear above. Across all 32 paths, 28,918 inputs matched and 3,338
were unsupported or errored. No returned trace differed in this
sample. The [separate campaigns](properties/README.md#scalar-sized-and-child-stream-cross-checks)
exercise different seeds, historical reductions and changed predicates.

Blood still lacks multi-choice shrinking. V lacks sized shrinking.
Java covers nested integer leaves but still lacks pair and sibling
reduction. TypeScript supports specific tree shapes and synchronous
schedules. No claim about general concurrent scheduling follows from
these tests.

### Clever at 9460344

[Clever 0.4.0](implementations/clever/README.md) adds an independent
native path. Its law runner checked 248 inputs. The verifier matched
259 of 739 frozen histories (8,632 callbacks) and skipped 480. It
matched 84 of 1,008 ranked inputs, covering all six inputs in each
of 14 families. It returned errors for the other 924. Failure
generation, replay and shrinking remain open.

All 33 paths matched all 60 [seed transport checks](properties/reports/seed-boundaries-matrix.json).
Two fresh campaigns exposed a probability type mismatch and a
logarithm rounding difference that changed a large integer draw.
The [historical comparison](properties/reports/clever-original-matrix.json)
retains the latter and its reduction. See [reproduction commands](properties/README.md#seed-transport-and-clever)
for the corrected comparisons and the 672 fresh inputs.

### Sized generation and scalar tape compatibility

Blood 0.0.19 added ten binary, Unicode and character families. At 1818e4b
it matched 320 of the 1,008 shared generation histories across 52 complete
families. V matched 392 across 64 families. Clever's new scalar replay
support does not increase its 14 generation families. The [separate replay
comparison](properties/README.md#scalar-tape-compatibility) includes both
raw and compressed choices, changed predicates, malformed lengths, legacy
integer widths and unused text. At c4744bd, 30 of 33 paths rejected
complete unused non-scalar text that the pinned reference accepts.
Structural acceptance of a suffix never implies that the worker can
generate or consume it as a Unicode string.

At b8646ce all 33 paths matched the [same 1,296 probes](properties/reports/scalar-tapes-after.json)
and [1,232 more at seed 1452311](properties/reports/scalar-tapes-fresh.json).
The second run checked 466 reproductions, 466 repaired predicates and 300
invalid requests per path. The worker event and consumed payload are compared
against the generated failure because direct reference replay omits the
choice nodes and blob. These probes cover scalar integer and affine replay.
They do not establish compatibility for other choice types or shrink traces.

### Clever scalar generation and V landmark sampling

Clever 0.4.0 at 0d98b2f matched 35 of 168 complete sampled families
(210 histories), up from 14. It matched 393 frozen runs, 13,540 callbacks
and 134 independent failure replays, skipping 346 unsupported histories.
The native check exercised 4,096 seeds. Its reducer supports one signed
integer or affine draw with a span up to 2⁶³ − 6 and signed 64-bit outputs.
The [21-family campaign](properties/README.md#clever-shrinking-and-short-integer-tapes)
at seed 1452321 found two generation differences in V 0.5.3. At cbd79be
V deduplicates the combined narrow-range pool. Both one-draw witnesses
and the fresh controls are in the [landmark comparison](properties/README.md#signed-32-bit-landmarks).
All 33 paths matched 154 exact short failure tapes, including 32 cases
where raw and compressed payloads tied in length.

At cbd79be the 33 paths each matched 1,008 scalar histories and 566
supplemental boundary checks. The latter include 96 repeated histories.
The generation ranking is based on the separate six-per-family sample.

### Multi-draw generation

At 26d2e98 the six-per-family comparison measured Clever 0.4.0 at 54 of
168 complete families (332 histories), Blood 0.0.19 at 64 (392), and
V 0.5.3 at 64 (392). Each supported four of six histories in each of
the dependent-pool and dependent-span families. Partial results do
not count as complete. Clever verified 544 frozen histories, 18,627
callbacks and 134 independent failure replays, skipping 195 histories.
Blood verified 572 histories, 19,462 callbacks and 134 replays, skipping
167. All 33 paths matched the [86 scheduler and exhaustion checks](properties/README.md#series-generation).

### Position selection and sequence replay

The [generation comparison](properties/reports/series-generation-matrix.json)
at 26d2e98 matched 1,472 histories on each of 33 paths across 19 families.
The [counted replay comparison](properties/reports/series-counted-replay.json)
at 05c497e matched 493 checks per path, including three historical
regressions. Both used hegeltest 0.6.1 and libhegel 0.53.8.

Blood 0.0.19, Clever 0.4.0, V 0.5.3 and Racket each passed 401 historical
failure replays and 401 changed predicates. The first three native
verifiers now check 198 tapes each, including 64 list failures whose
generation remains unsupported. V and Blood checked 572 of 739 frozen
histories (19,462 callbacks). Clever checked 544 (18,627 callbacks).
These supplemental runs leave the six-per-family ranking unchanged.
[Commands and scope](properties/README.md#sequence-comparisons)

### Sized choices in Clever

At c5f3b17 Clever 0.4.0 matched all six samples in 64 of 168 families
and four each in dependent-pool and dependent-span (392 of 1,008
histories overall). The standalone verifier matched 572 of 739 frozen
histories, 19,462 callbacks and 198 replays. It skipped 167 histories
for generation. The Unicode round-trip law passed 246 inputs and the
fixed controls rejected incompatible tags, invalid scalar values and
an out-of-range emoji. Text and byte shrinking remain open.

All 33 paths matched 480 fresh histories across ten families and 63
alphabet checks. Clever and Racket matched 2,082 historical inputs.
[Commands, versions and reports](properties/README.md#alphabet-equivalence-and-sized-choices)

### Wide scalar generation and replay

At a7e9ebd, Blood 0.0.19, V 0.5.3 and Clever 0.4.0 each cover
79 of 168 ranked families, up from 74. Each matched 474 of 1,008
histories and returned worker errors for the other 534. Each native verifier matched 577 of 739 frozen
histories (19,509 callbacks), skipped 162 histories for generation
and reproduced 198 failure tapes independently.

All 33 paths matched [2,070 unsigned and dependent histories](properties/README.md#unsigned-wire-boundaries).
V and Racket also [replayed 323 historical failures](properties/reports/v-wide-replay.json)
and checked 323 changed predicates each. They skipped 60 nonfailures.
That earlier replay comparison allowed different compression bytes.
See the [V replay instructions](implementations/v/examples/README.md#wide-failure-tapes).

The [wide integer comparison](properties/README.md#wide-integer-generation)
matched 1,653 histories and 126 targeted interval placements per path
across all 33 workers at 523d06a. A separate 2,724-case historical
comparison covered Blood, Clever, Racket and V. Those inputs include
repeated programs and should not be added to the ranking. These are
generation checks. In particular, passing large domains does not show
that shrinking or replay works at those widths.

### Wide failure shrinking and replay bytes

At 338c687, Blood, Clever, V and Racket each matched
[1,436 generation and shrink histories](properties/reports/native-wide-shrink-matrix.json).
The first three workers accept magnitudes through 1,088 bits and shrink
narrow intervals with spans up to 2⁶³ − 6. The new families cover signed
128-bit failures, wide offsets, residue filters and two block patterns.
Each worker also matched [1,553 exact replay envelopes and 1,553 changed
predicates](properties/reports/native-wide-strict.json) across those
histories and the long tapes below. There were 108 nonfailures to skip.

All 33 paths matched [225 long-tape cases](properties/reports/long-tapes-matrix.json)
including the 129-byte regression. Zig widened its public scalar from
`i1088` to `i1096` for signed storage. These comparisons stop at 147
payload bytes and do not establish arbitrary DEFLATE equivalence.
[Commands and limits](properties/README.md#wide-failures-and-long-integer-tapes)

### Cloned streams, child prefixes and mixed mutations

At 729d39f Java reached 168 of 168 ranked families. The ranked run uses
six histories per family. Erlang, both Elixir paths and both C++ paths
reached 151 of 168 (906 matches and 102 unsupported inputs each). The
C++ ranking was rechecked at 8517105. Those five paths still lack pair
and sibling reductions. Eighteen paths match the full ranked sample.
These results do not cover arbitrary branching, concurrent callbacks
or unbounded pair reduction. Java uses signed distances up to 2⁶⁰ for a
pair and requires equal bounds or two zero-based ranges.

* Java, Go and Racket matched [624 generated cases](properties/reports/java-clones-matrix.json)
  across all 26 stream families. [Strict replay](properties/reports/java-clones-strict.json)
  at ad9bf37 covers 436 failures per path, including exact envelopes and
  436 repaired predicates. The 188 nonfailures supplied no blob. An earlier
  Racket worker reported a reproduction error for every repaired predicate.
  It now exposes the passing event to the verifier. Java separately matched
  962 sibling inputs (667 replays) and 3,715 pair inputs (2,604 replays).
* At b48d80a six of seven paths matched [1,299 saved cases](properties/reports/stream-chains-matrix.json).
  Independent C++ missed seven. The mixed parent mutation repair at
  8517105 matched all 1,299 cases on both paths in the [C++ rerun](properties/reports/stream-chains-cpp-matrix.json)
  and all [433 further histories](properties/reports/cpp-mixed-matrix.json).
* The 23 paths with stream support were checked on [36 mixed schedules](properties/reports/stream-mutations-matrix.json)
  and [42 replay probes](properties/reports/clone-prefix.json). The earlier
  results retain both [mutation](properties/reports/stream-mutations-before-matrix.json)
  and [prefix](properties/reports/clone-prefix-before.json) failures.

Native checks used OpenJDK 21.0.13 with ECJ 3.40.0, GCC 14.2.0,
Erlang/OTP 28, Elixir 1.19.7, Go 1.26.12, Ruby 3.4.6 and Python 3.12.14. Java passed
73 native tests, Erlang 47 and Elixir 41 plus 54 adapted tests.
Each of those six newly ranked paths verified 739 frozen histories,
25,261 callbacks and 198 replays. See [reproduction commands](properties/README.md#cloned-stream-reductions-and-partial-replay).

### Paired branches and exact compression

The [ranked sample](properties/reports/matrix.json) at 74d7f16 updates
six paths against the same 1,008 programs (six per family). Erlang,
both C++ APIs and both Elixir APIs advanced from 151 to 168 complete
families. V advanced from 79 to 88, matching 552 programs. The other
456 returned errors. Across 33 paths, 23 complete all 168 sampled
families, seven complete 142, and Blood and Clever complete 79 each.
These counts measure the sample only.

* [Paired draws](properties/reports/branch-pairs-matrix.json) cover
  1,020 varied-budget programs across 17 families. The five newly
  complete paths, Java and Racket each matched all 1,020.
* [V and peers](properties/reports/v-streams-matrix.json) compared
  288 fresh programs and 36 mutation cases across 24 paths. All matched.
  [Strict replay](properties/reports/v-streams-strict.json) used the 288
  and two Java campaigns. V, Go and Racket each reproduced 485 failures
  byte for byte, passed 485 changed predicates and skipped 239 nonfailures.
* [F213 before](properties/reports/branch-blocks-before-matrix.json)
  includes 128 programs and one reduction. Both Rust paths matched all
  129. Each of the other 22 paths had 57 byte differences. At 2554d41
  the [expanded comparison](properties/reports/branch-blocks-matrix.json)
  adds 192 varied inputs and a short match-search regression. All 24
  paths matched all 322, including six 300-byte bodies.
  [Independent replay](properties/reports/branch-blocks-strict.json)
  checked 322 failures and 322 changed predicates per path in V, Go and
  Racket. Block sizes beyond 300 bytes and exceptional Huffman tables
  still need evidence. The nine paths without child streams remain outside
  this comparison.

See the [reproduction commands](properties/README.md#paired-branches-and-compressed-replay)
for hegeltest 0.6.1 and libhegel 0.53.8.

### Child streams across four more native paths

At a060068, the [ranked matrix](properties/reports/matrix.json) uses the
same six samples per family as the previous run. SBCL completed all 168
families (1,008 matches), V completed 105 (630 matches) and Blood and
Clever completed 88 each (552 matches). All four had zero mismatches.
The remaining 378 V requests and 456 each for Blood and Clever returned
errors. Across all paths 24 now match all six examples in every family.
Six paths still lack the 26 child-stream families. This sample does not
establish complete equivalence.

* The [stream comparison](properties/reports/new-streams-matrix.json)
  combines 432 new Blood programs, 288 Clever and 216 SBCL with 36 mixed
  mutations and 322 compression cases. All four and Racket matched
  1,294 of 1,294. [Independent replay](properties/reports/new-streams-strict.json)
  covered 974 failures and 974 changed predicates per new path. The other
  320 were nonfailures. Each path also passed [42 shortened and exhausted
  stream probes](properties/reports/clone-prefix-new.json).
* The [paired comparison](properties/reports/expanded-pairs-matrix.json)
  combines 544 V programs, 204 SBCL programs and 96 wide reductions at
  depths one through five. SBCL, V, Go and Racket matched all 844.
  [V, Go and Racket](properties/reports/v-pairs-strict.json) replayed
  488 failures and skipped 152 nonfailures. [SBCL, V and Racket](properties/reports/sbcl-pairs-strict.json)
  replayed 237 and skipped 63. Both sets include the same 96 wide
  programs and check the exact blob and a changed predicate per failure.
* [F214](docs/findings.json) records a rejected probe missed by the
  first SBCL reducer. [All 25 paired paths](properties/reports/child-limits-matrix.json)
  now agree on 36 zero-boundary inputs. Blood and Clever still lack
  paired reduction. These checks do not cover arbitrary mixed trees.

[Commands and versions](properties/README.md#child-stream-campaigns-for-blood-clever-sbcl-and-v)
include separate seeds for each port and the original reduced discrepancy.

### Paired reduction and structured choices

At 7a6066d Blood and Clever each completed 105 ranked families (630
matches), V 137 (822 matches) and C# and F# 151 (930 matches each).
The remaining ranked requests returned 378 errors each for Blood and
Clever and 186 for V. The two .NET paths each diverged on 78 histories.
[F215](docs/findings.json) records how their initial stream implementations
skipped shrinking for paired failures.

| Comparison | Paths | Matches per path | Exact replay and changed predicate per replay path |
| --- | --- | ---: | ---: |
| [Two child draws](properties/reports/paired-ports-matrix.json) | Blood, Clever, V, SBCL, Racket | 540 | [419, excluding Racket](properties/reports/paired-ports-strict.json) |
| [Stream schedules](properties/reports/dotnet-streams-matrix.json) | C#, F#, Racket, Go | 574 | [470 for C# and F#](properties/reports/dotnet-streams-strict.json) |
| [Counted sequences](properties/reports/v-counted-matrix.json) | V, SBCL, Go, Racket | 1,153 | [747, excluding Go](properties/reports/v-counted-strict.json) |
| [Composition and uniqueness](properties/reports/v-shapes-matrix.json) | V, SBCL, Go, Racket | 720 | Generation only |

Strict replay skipped 121, 104 and 406 nonfailures respectively. Both
.NET workers also passed [42 prefix checks](properties/reports/clone-prefix-dotnet.json).
The first V counted run had three invalid copied elements. The comparison
includes its reduction, the original programs and 720 fresh programs.
[All 31 counted paths](properties/reports/count-mutations-matrix.json)
matched at budgets 10, 11 and 12 on nine pairs of fixed and varying
bounds. V's standalone verifier now covers 601 histories, 20,282 callbacks
and 198 replays, with 138 histories still skipped. V collection shrinking
outside counted sequences remains open.

See [commands and campaign seeds](properties/README.md#paired-children-counted-draws-and-composition).

At 1f21fab C# and F# each matched 1,008 ranked programs across 168
families. The [paired rerun](properties/reports/dotnet-pairs-matrix.json)
matched all 540 programs on C#, F#, SBCL, V and Racket. Each .NET path
passed [435 exact replays and 435 changed predicates](properties/reports/dotnet-pairs-strict.json),
skipping 105 nonfailures. Each standalone verifier matched 739 histories,
25,261 callbacks and 198 replays. Mixed child types remain open.

At 11ae540 V matched 846 ranked programs in 141 families.
[Four address families](properties/reports/v-address-matrix.json)
matched 256 fresh programs each on V, Go, Racket and SBCL. The V
standalone run covered 637 histories, 21,434 callbacks and 198 replays.
It skipped generation on 102 histories. These checks exercise generation
of IP addresses and UUIDs, leaving their shrinking and replay open.

### Changed predicates on child pairs

At 50ee668 all 29 paired-stream paths matched the [36 fixed-zero
programs](properties/reports/child-limits-expanded-matrix.json), then
passed [36 exact replays and 36 predicate changes per path](properties/reports/child-limits-expanded-strict.json).
The [first comparison](properties/reports/child-limits-pass-errors.json)
caught 144 errors across Nim, Julia and both Clojure paths. Their standalone
checks each matched 739 histories, 25,261 callbacks and 198 replays.
[Reproduction instructions](properties/README.md#passing-replay-of-paired-child-draws)
distinguish the older, weaker combined check from strict replay. This
comparison excludes Haskell, Lean, Odin and Zig, which lack paired streams.

### Counted sequences and binary32 rounding

At 1c340c2 Blood and Clever each matched 738 ranked inputs in 123
families, with 270 errors each. V matched 900 inputs in 150 families
with 108 errors. All three paths matched their supported frozen runs.

| Paths | Frozen histories | Callbacks | Replays | Skipped histories |
| --- | ---: | ---: | ---: | ---: |
| Blood and Clever, each | 577 | 19,509 | 198 | 162 |
| V | 669 | 22,458 | 198 | 70 |

[Counted programs](properties/reports/new-counted-matrix.json) matched
486 of 486 on Blood, Clever, V, SBCL and Racket, including 54 length
copy probes. Blood, Clever and V passed [273 exact replays and 273
predicate changes](properties/reports/new-counted-strict.json) each,
skipping 213 nonfailures. Blood and Clever support counts up to 1,024.
Shrinking to a positive minimum currently requires a maximum of ten or less.

V, SBCL, Go and Racket each matched [1,624 float programs](properties/reports/v-floats-matrix.json),
[576 replay checks](properties/reports/v-floats-replay.json) and
[36 changed-domain probes](properties/reports/v-floats-bounds.json).
V float shrinking remains open. [F217](docs/findings.json) records a
premature overflow on both Ruby paths found by the
[66 rounding probes](properties/reports/float-rounding-before.json).
At f04ba26 all 31 paths with binary32 support matched the
[rerun](properties/reports/float-rounding.json). Both Ruby paths also
matched [1,284 generation cases](properties/reports/ruby-rounding-matrix.json)
and all 1,008 ranked inputs. Their standalone checks each matched
763 histories, 26,554 callbacks and 220 replays, including API-specific cases.

[Commands and seeds](properties/README.md#counted-sequences-and-binary32-rounding)
cover generation, replay and negative controls.

### Recursive generation and replay on 33 paths

At d530ac2 every path matched [96 fresh tree programs](properties/reports/tree-ports-matrix.json)
with integer leaves at precision boundaries. [Independent replay](properties/reports/tree-ports-replay.json)
passed for all 3,168 combinations. One program per path required a forced
final stop after truncation. The other 95 required an error. The replay
comparison checks decoded tape contents and complete callbacks, leaving
byte equality of compressed envelopes open.

The [position probes](properties/reports/tree-positions.json) independently
edit 24 choices in a complete pair and an abandoned attempt. Eight edits
must rebuild the same consumed tape. Sixteen must fail. The reference
exposes only the public draw on direct replay, so the original generation
callback supplies the expected nodes.

| Path | Ranked families | Matched inputs | Errors | Frozen histories | Callbacks | Replays | Skipped generation |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Blood | 127 | 762 | 246 | 583 | 19,701 | 198 | 156 |
| Clever | 127 | 762 | 246 | 583 | 19,701 | 198 | 156 |
| V | 154 | 924 | 84 | 675 | 22,650 | 198 | 64 |

Each of these three workers matched [1,711 saved cases](properties/reports/tree-new-history.json).
They also matched [768 fresh inputs](properties/reports/tree-new-matrix.json)
each alongside Racket and Go. These campaigns do not cover recursive
shrinking. Blood and Clever accept depths through 64 and leaf budgets
through 1,024. V allows depth 100 and 4,096 leaves.

V also matched [289 address replays](properties/reports/v-address-replay.json)
including every IPv4 prefix length, plus [44 network limits](properties/reports/v-address-bounds.json)
with invalid offsets immediately above the last host.
[Reproduction commands](properties/README.md#tree-positions-and-integer-leaves-across-native-ports)
include fresh seeds and worker cohorts.

### List shrink scheduling and structured generation

The [ranked sample](properties/reports/matrix.json) now has 27 of 33
paths matching all 168 families. Each family contains only six inputs.
The new fixed-pair witnesses show why the supplemental checks matter.

| Path | Matched families | Matched inputs | Errors | Frozen histories | Callbacks | Replays | Skipped generation |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Blood | 141 | 846 | 162 | 607 | 20,474 | 198 | 132 |
| Clever | 141 | 846 | 162 | 607 | 20,474 | 198 | 132 |
| V | 168 | 1,008 | 0 | 739 | 25,261 | 198 | 0 |

Blood and Clever added tuples, branches, nested records, shared copies,
unique sequences and sets. Their remaining ranked errors cover 14 list
families, nine float families and four address or UUID families.
The [structured checks](properties/reports/new-shapes-matrix.json)
exercise generation and retry order. General shrinking of composed
values remains open.

V now reduces zero-based integer lists of variable length and fixed
pairs. An improving sort used to promote later probes to the same
priority. See [F218](docs/findings.json) and the [first comparison](properties/reports/v-lists-before-matrix.json).
The [strict replay results](properties/reports/v-lists-strict.json)
cover 677 failures and 677 changed predicates per path across V, Go,
Python, Racket and SBCL. See the [commands and seeds](properties/README.md#nested-generators-and-list-probe-order).

### Fixed-pair probe order after sorting (F218)

All 13 paths with differences in the [original check](properties/reports/pair-order-matrix.json)
now schedule the probes independently of sorting. This covers both C++
frontends, C#, F#, Java, Julia, Lean, Nim, both ranked Ruby frontends,
both Swift frontends and TypeScript. Each native regression checks the
order of the last proposals before the final pair.

| Cohort | Paths | Histories per path | Exact failure blobs per path | Changed predicates per path |
| --- | ---: | ---: | ---: | ---: |
| [Repaired](properties/reports/pair-order-fixed.json) at 8bcf8ef | 13 | 205 | [120](properties/reports/pair-order-fixed-strict.json) | 120 |
| [Already matched both witnesses](properties/reports/pair-order-peers.json) at b5da877 | 18 | 205 | [120](properties/reports/pair-order-peers-strict.json) | 120 |

All checks matched. The other 85 histories per path had no failure to
replay. Blood and Clever remain unsupported for these checks. The
[commands and sampling rules](properties/README.md#fixed-pair-order-after-sorting)
cover fixed pairs with nonnegative integer elements and sum thresholds.
General list predicates and arbitrary element types remain open.

### Bounded fixed-pair failures and two more native reducers

The [169-family matrix](properties/reports/matrix.json) keeps all 1,008
previous inputs and appends six `fixed-pair-window` cases. All 33 paths
were rerun. Of 33,462 program comparisons, 32,550 matched and 912
returned errors. No completed trace differed. These finite results
do not establish general conformance.

| Native paths | Families matched per path | Inputs matched per path | Remaining ranked gaps |
| --- | ---: | ---: | --- |
| 27 paths | 169 | 1,014 | None in this sample |
| Blood and Clever | 145 | 870 | 11 variable list, nine float, four address and UUID families |
| Haskell, Lean, Odin and Zig | 143 | 858 | 26 stream families |

Blood 0.0.19 and Clever 0.4.0 each passed [605 fixed-pair histories](properties/reports/new-pair-order-matrix.json),
including F218, and [337 exact replays and changed predicates](properties/reports/new-pair-order-strict.json).
Each standalone verifier still matched 607 frozen histories, 20,474
callbacks and 198 replays with 132 generation skips. The frozen corpus
does not measure the new fixed-pair reducer.

The [initial 144-window comparison](properties/reports/window-peers-matrix.json)
found two rejected program shapes and two incorrect predicates across
31 paths. The [four repaired paths](properties/reports/window-fixed-matrix.json)
and both new reducers matched all 144. The [29 paths](properties/reports/window-peers-strict.json)
and [four fixes](properties/reports/window-fixed-strict.json) each passed
96 exact replays plus 96 lower and 96 upper bound controls. See
[commands and seeds](properties/README.md#closed-failure-intervals-on-integer-pairs).

All [19 original bindings](baselines/README.md#generated-callback-comparisons)
received the same six new ranked inputs. Their callback comparisons
matched 77 of 114 runs and 45 of 57 replays. These totals include
frontend and engine differences and are separate from native scores.

### Variable list windows and forced replay

The [170-family sample](properties/reports/matrix.json) uses six programs
per family, 1,020 per path and 33,660 comparisons overall. Twenty-seven
paths matched all sampled histories. Blood and Clever matched 157 families
each, leaving nine float and four address or UUID families. Haskell, Lean,
Odin and Zig matched 144 each, leaving 26 stream families.

Blood 0.0.19 and Clever 0.4.0 each matched 671 of 739 frozen histories,
23,085 callbacks and 198 replays. Both skipped 68 histories. See the
[additional comparisons](properties/README.md#closed-failure-intervals-on-variable-length-lists)
and [original binding results](baselines/README.md#generated-callback-comparisons).

### Forced list decisions during reproduction

[F220](properties/README.md#forced-list-replay) found a shared disagreement
on a forced flag in all 33 paths. After repair, each path passed the
[21 altered tapes](properties/reports/list-markers-after.json),
[117 list replay checks](properties/reports/list-markers-after-replay.json),
[three shrink histories](properties/reports/list-marker-cuts-matrix.json)
and [48 fresh histories](properties/reports/list-marker-fresh-matrix.json).
The pinned oracle was hegeltest 0.6.1 with libhegel 0.53.8. It reports
the explicit replay draw or rejection. The additional checks reconstruct
the expected canonical choices and compare the consumed tape separately.

The new probes are supplemental. Rechecking the ranked sample preserved
every worker's score. The result leaves the stream, float and address
gaps above open, along with behavior outside these finite tests.

### Cloned streams in Haskell, Lean, Odin and Zig

At 606cd81, 31 of 33 paths matched all 170 sampled families. The
[ranked sample](properties/reports/matrix.json) has 33,504 matches in
33,660 comparisons. Blood and Clever still lack nine floating-point and
four address or UUID families each.

With hegeltest 0.6.1 and libhegel 0.53.8, GHC 9.12.2, Lean 4.37.1,
Odin dev-2026-08-nightly 902106f and Zig 0.14.1 each matched
[3,058 histories](properties/reports/stream-ports-matrix.json).
Each also matched [2,207 exact replays and changed predicates](properties/reports/stream-ports-strict.json).
The remaining 851 inputs produced no failure. [Racket](properties/reports/stream-racket-matrix.json)
matched all 2,288 fresh programs. Historical rechecks exposed different
compressed child records in all four ports and six Haskell pair shrink
differences. See F222 and F223 in the [findings](docs/findings.json)
and the [commands and seeds](properties/README.md#four-native-stream-workers).
General shrinking of mixed child layouts and exact compression beyond
300 bytes remain open.

## Experimental Rattle

At 5fe2e39 the native worker matched all six inputs in each of the
170 [matrix](properties/reports/matrix.json) families, with zero errors
and zero differences. The standalone verifier matched 739 generation
histories and 198 failure replays, with no skips. Three additional
[catalog comparisons](properties/README.md#rattle-catalog-recheck)
matched 12,240 histories and 4,268 independent replays. These are finite
tests. The [proof boundary](implementations/rattle/MAINTENANCE.md#current-native-evidence)
covers specified functions and methods, leaving whole-worker equivalence open.

### Initial measurements

At fadd92d, [Rattle](implementations/rattle/README.md) passed 15 native
tests and the linked worker verdict. AnTT checked the 17 total functions
and methods in the library, including signed replay, forced Boolean
choices, bounded interval projection, offset round trips and local shrink
ordering. The contracts do not cover the full generator or shrink schedule.

The standalone verifier matched 477 frozen generation histories, skipped
262 and independently replayed all 198 failures. The native worker matched
[608 fresh runs](properties/reports/rattle-native.json) across 19 families.
On the shared sample it matched 223 inputs, returned unsupported errors
for 785 and differed on none of the returned traces. It matched all six
inputs for 29 of 168 families. Collection shrinking, compressed output,
wide generation and floating-point choices were open at that revision.

The [extended contracts](implementations/rattle/MAINTENANCE.md#additional-checked-kernels)
add multiply-high sampling equivalence, minimum signed byte widths,
one-byte and Boolean round trips, and an independent total binary search
for the least failing nonnegative threshold choice. Both native targets
passed again (18 tests). A rerun at 178859c matched the earlier matrix
results on the same 1,008 inputs. The [negative control](properties/reports/rattle-control.json)
detected every deliberately altered forced flag.

The [signed replay campaign](implementations/rattle/MAINTENANCE.md#signed-64-bit-replay-probes)
checks compressed input as well as raw envelopes. All 1,042 valid responses
matched and all 640 invalid probes were rejected after widening scalar
replay to signed 64-bit values. This adds a checked identity and rejection
contract for signed 64-bit choices. The native suite now has 20 tests.

After the catalog expanded to 170 families, the 178859c worker matched
223 of 1,020 inputs across the same 29 complete families. It reported
797 unsupported inputs and no differing returned traces.

At 285c778 the native Rattle worker matched 260 inputs across 37 complete
families, with 760 unsupported and no differing responses. A separate
[seven-family campaign](properties/reports/rattle-wide.json) matched 224
varied-budget programs. At 888666c signed 64-bit generation and short
failure compression raised the Rattle sample to 335 matches with 685
unsupported requests and zero differing responses. All 240 fresh
[signed programs](properties/reports/rattle-signed.json) and all 255
[interval edits](properties/reports/rattle-interval-four.json) across four
program shapes matched.

The earlier merged sample at d4900ab covered 34 paths and 34,680
comparisons. It recorded 33,839 matches. Thirty-one paths matched all
170 sampled families, two matched 157 each and Rattle matched 54.
Earlier results retain the cohorts tested at their recorded revisions.

At 61929ea the native Rattle path matched 443 inputs with 577 unsupported
and zero differences. All six inputs matched in 72 of 170 families.
[Counted generation and shrinking](properties/README.md#counted-rattle-comparisons)
added 18 families. AnTT checked the local element bound and continuation
length. Callback order, compression and minimum selection have empirical
evidence only.

At 0fbd20c, fixed pairs and variable lists brought the native Rattle
sample to 88 of 170 complete families, 539 exact matches and 481
unsupported requests. The [vector campaign](properties/reports/rattle-vectors.json)
matched 256 fresh histories. Native verification matched 609 of 739
generation histories and 198 of 198 failure replays.

At df26c66, Rattle matched 656 of 1,020 matrix programs and all six
inputs in 107 of 170 families. There were 364 unsupported requests and
no differing responses. The [stream comparisons](properties/README.md#rattle-stream-reductions)
matched 368 fresh cases. The [full interval comparison](properties/reports/rattle-interval.json)
matched all 490 edits across seven shapes. The depth check has an AnTT contract.
Clone scheduling, ownership and complete shrink traces have test evidence.

At a26eb50 the [collection and tree comparisons](properties/README.md#rattle-selection-and-tree-campaigns)
brought the native matrix to 124 of 170 complete families. There were
758 matches, 262 unsupported responses and zero differences. The verifier
matched 638 generation histories and 198 failure replays. A separate
Rattle check of the 256 fresh Boolean boundary cases and 192 nested
Boolean products matched all 448. Earlier cohorts remain unchanged.

### Six initial generator comparisons

The 170-family sample at 598d6f4 and c968889 measured 1,020 programs per
path. Each path reported unsupported requests for every unmatched input.
[Commands](properties/README.md#first-comparisons-for-ada-dart-fortran-lira-logtalk-and-swi-prolog)
and the [matrix](properties/reports/matrix.json) distinguish complete
families from partial coverage.

| Path | All six inputs matched | Matched inputs | Errors |
| --- | ---: | ---: | ---: |
| Ada | 17 | 108 | 912 |
| Dart | 2 | 12 | 1,008 |
| Fortran | 17 | 105 | 915 |
| Lira | 1 | 6 | 1,014 |
| SWI-Prolog | 21 | 159 | 861 |
| Logtalk on SWI-Prolog | 21 | 159 | 861 |

No returned traces differed. The Logtalk object and Prolog predicate
share a sampler. The Lira program calls native math devices. The sample
leaves general shrinking and failure replay open for these ports.

### Nine new language paths

The [ranked sample](properties/reports/matrix.json) at fa715ab covers 43
paths, 170 families and 43,860 comparisons. It records 34,784 exact
matches. In addition to the six paths above, Free Pascal matched 108
inputs across 17 complete families, Pharo Smalltalk matched 126 across
21 and GnuCOBOL matched 54 across nine. All other inputs on these three
paths returned errors. Each worker still has substantial unsupported
behavior, including general shrinking and blob replay.

All nine and Racket matched [193 Boolean histories each](properties/reports/boolean-initial-matrix.json).
The [Ada and Pascal comparison](properties/reports/ada-pascal-matrix.json)
includes two reductions among 818 inputs. [SWI-Prolog, Logtalk and Pharo](properties/reports/logic-initial-matrix.json)
matched 758 inputs each, including two reductions. The standalone
verifiers for the logic ports and Pharo matched 264 of 739 histories,
8,679 callbacks and skipped 475 histories. The [Dart](properties/reports/dart-initial.json),
[COBOL](properties/reports/cobol-initial.json), [Fortran](properties/reports/fortran-initial.json)
and [Lira](properties/reports/lira-boolean.json) campaigns matched 320,
60, 192 and 160 inputs respectively. See F224 through F228 for the
regressions and [reproduction steps](properties/README.md#nine-language-rechecks).

### Weighted Boolean decisions

At 44e1049, [42 native paths](properties/reports/boolean-boundaries-matrix.json)
matched all 384 histories each, including the [128 original inputs](properties/reports/boolean-boundaries-before.json).
Rattle was outside this run. The [law](properties/README.md#find-the-probability-that-changes-a-draw)
tests adjacent probabilities around a seed-specific transition. It exposed
three COBOL rounding errors despite a clean ranked Boolean sample.
Each program draws one value per callback. The supplemental checks
add no ranking points.

On the separate 170-family sample, Ada and Free Pascal now match
22 complete families each, Dart seven, Lira six and GnuCOBOL nine.
The first four gained five families each. Dart and Lira also matched
160 varied-budget histories each at seeds 1464093 and 1464092 respectively.

### Forced fields and copy proposals

[Boolean streams](properties/README.md#follow-a-boolean-through-a-tuple)
checks one shared random stream across flat and nested products. Its
48 schedules give 192 histories per budget group. The
[comparison](properties/reports/boolean-stream-matrix.json) at 236fe90
and [recheck](properties/reports/boolean-stream-recheck.json) at 41cdc25
cover 42 native paths. All matched the short histories. At budget 24,
35 paths matched and seven reported unsupported programs. Ada, COBOL,
Dart, Fortran, Lira, Free Pascal and Pharo later gained Boolean copy
scheduling in the [block recheck](properties/reports/boolean-block-recheck.json).
Rattle was untested. These are separate from the ranked sample.

The reduced regression uses seed 2 and a tuple containing a forced
false and a fair draw. The last pair at budget eleven is false, true.
Keep the probability on the choice and give both generators the same
structural label. The [recorded differences](properties/reports/boolean-copy-before.json)
show how treating them as separate families changed the first copy.

### Rattle scalar sequences and binary floating point

Through 5f6bf8a the native worker matches 872 of 1,020 matrix requests,
covering all six inputs in 143 of 170 families. The other 148 requests
were unsupported. The native verifier matched 698 of 739 generation
histories and 198 failure replays. The [fresh samples](properties/README.md#native-rattle-strings-and-floating-point)
add 376 comparisons. The contracts cover scalar rank, ordered floating
keys and replay given the computed keys. These checks leave the policy
construction and the floating sampler outside the proof.

### Repeated Boolean blocks

[The block law](properties/README.md#which-choices-can-be-copied-together)
changes tuple boundaries while holding seeds, field order and probabilities
fixed. The [initial comparison](properties/reports/boolean-block-matrix.json)
at 497124c found seven paths where the outer label retained the difference
between a fair draw and an explicit half weight. Those paths each matched
the 32 flat histories but missed 60 of the 64 grouped and nested histories.

The [recheck](properties/reports/boolean-block-recheck.json) at be90067
repeats all 384 stream histories and 96 block histories for those seven
and the seven newly supported paths. All 14 matched. All 42 paths
also matched the [48 fresh histories](properties/reports/boolean-long-matrix.json)
at ee866d7. Each path therefore has evidence for 528 histories across
the four subsets. Repeated measurements count once. These checks do not
cover Rattle, mixed integer products, shrinking or failure replay.

### Mixed pairs and destination bounds

[Mixed blocks](properties/README.md#what-happens-when-a-copied-integer-does-not-fit)
extends the Boolean block checks to disjoint integer ranges. The
[first group](properties/reports/mixed-block-matrix.json) at 8a690eb
and [second group](properties/reports/mixed-block-new.json) at df0ae25
matched 128 histories each per path. All 42 paths then matched
[64 fresh histories](properties/reports/mixed-next-matrix.json).
The sign change exposed a unit step on case eleven in 11 of the first
32 schedules and 5 of the next 16. Rattle was outside these runs.

All 43 ranked paths now match all six saved `tuple-copies` inputs.
This sample is separate from the mixed histories. The seven rechecked
paths gained 50 matching inputs across the ranked matrix with no losses.
The wider signed intervals still have different limits across ports.
Lira uses a fixed-point approximation near the distribution boundary.
The mixed examples exercise generation and copying only.

### Address generators and integer controls

[The address checks](properties/README.md#which-address-choices-survive-a-change-of-representation)
matched 288 histories on 37 paths after the V repair. A further 144
histories matched on 36 paths. These comparisons cover generation.
Blood also reproduced 192 separate failure and replay probes.

At d05c533 the six rechecked paths gained 175 matches on the shared
1,020-input sample with no losses. Blood and Clever each match 161
families, SWI-Prolog and Logtalk each match 28, Dart matches 21 and V
matches 170. The original V tuple errors and the [Dart rounding
witness](properties/reports/dart-address-before.json) remain separate
from the [Dart recheck](properties/reports/dart-address-recheck.json).
The same-language workers can share code. Passing a sampled family
does not establish conformance for all generator combinations.

### Open floating-point intervals and exact replay

A change to an endpoint can alter both the legal values and the minimum
magnitude recorded on the tape. [Reproduce the comparisons](properties/README.md#when-do-open-float-bounds-change-the-tape)
with hegeltest 0.6.1 and libhegel 0.53.8.

* All 31 [initial paths](properties/reports/float-open-before.json) passed
  the closed controls. Only the Python adaptation passed all 192 open
  cases. See [F235 and F236](docs/findings.json) for the smallest cases.
* [Thirty paths](properties/reports/float-open-recheck.json) and
  [six more](properties/reports/float-open-six.json) now match 256
  interval histories and 192 additional zero and normal boundary histories
  each. [Rattle](properties/reports/rattle-branch-float.json) separately
  matched the first 256.
* Blood, Clever, Dart, Logtalk and SWI-Prolog each matched another 1,284
  historical generation cases ([four paths](properties/reports/float-long-four.json),
  [Clever](properties/reports/float-long-clever.json)). Dart and both
  logic paths initially rejected [rounding](properties/reports/float-rounding-five-before.json)
  and [boundary](properties/reports/float-bounds-five-before.json) replay.
  All five now match [66 rounding probes](properties/reports/float-rounding-five.json),
  [36 boundary probes](properties/reports/float-bounds-five.json) and
  [526 single-choice reproductions](properties/reports/float-open-replay.json).
  These measurements cover neither general float shrinking nor arbitrary tapes.

The [ranked sample](properties/reports/matrix.json) remains six histories
per family. Five paths gained nine float families each. Blood and Clever
bring the total matching all 170 sampled families to 34 of 43 paths.
Supplemental histories reuse inputs across checks and earn no extra rank.

### Dependent schedules and large integer draws

At hegeltest 0.6.1 and libhegel 0.53.8, Dart gained six complete sampled
families, Fortran seven, Ada and Free Pascal two each. Dart now matches
36 of 170 sampled families. Ada, Fortran and Free Pascal each match 25.
Each of those three matches only two of six `integer-i128-seam` inputs.
Pascal's wider bounds apply to scalar generation. Its dependent intervals
still use 64-bit endpoints.

[Four paths](properties/reports/dependent-schedule-four.json) matched
192 generated dependent histories, 42 budget checks and 96 wide integer
cases. [Another 33](properties/reports/dependent-schedule-many.json)
matched the latter two sets. The same 37 matched the one-draw reduction
of [the Fortran rounding discrepancy](properties/README.md#reproduce-the-fortran-rounding-difference).
The [schedule law](properties/dependent_schedule.py) checks equality of
trace prefixes and the recorded bounds when endpoints coincide.
These supplemental checks reuse cases and do not change the denominator.

### Translated arbitrary-size integers

With hegeltest 0.6.1 and libhegel 0.53.8 the
[translation check](properties/README.md#do-large-integers-keep-their-positions-when-you-move-the-bounds)
keeps interval width, sign, seed and budget fixed. It compares single
draws and dependent triples. Initially 20 of 37 paths matched all 160
histories. The [first 33](properties/reports/translate-check.json) and
[remaining four](properties/reports/translate-last.json) now match those
histories and 384 additional ones each. Ada, COBOL, Fortran, Lira, Pascal
and Rattle were outside this native run. A separate
[Rattle compatibility build](properties/reports/translate-compat.json)
matched all 272 scalar histories and rejected all 272 dependent requests.
It uses rustc without contract checks. This evidence covers generation, including
the constraints and decimal tags in choice nodes. Arbitrary-width replay
and shrinking remain separate capabilities.

Dart matched [256 fresh boundary and large integer cases](properties/reports/dart-arbitrary.json)
and gained three ranked families, reaching 39. SWI-Prolog and Logtalk
each reached 43, and Pharo reached 28. The [matrix](properties/reports/matrix.json)
still scores six histories per family. The supplemental checks add no rank.

The [original binding comparison](baselines/README.md#compare-the-same-positions-in-very-large-intervals)
uses the same 160 inputs. Six original bindings match all of them, Lean
matches 14 and Elixir 20. Eleven comparison adapters skip these intervals.
The direct Lean control covers only the scalar subset. Its result isolates
a core version difference on those histories.

### Wide integer replay after changing the property

[Ten replay variants](properties/wide_replay.py) use 80 single-draw programs
and seeds from the translation campaign with hegeltest 0.6.1 and libhegel
0.53.8. At 380298d, [five paths](properties/reports/wide-replay-before.json)
and [32 more](properties/reports/wide-replay-many.json) yielded 28 complete
matches. [Blood, Dart, Logtalk, Pharo and SWI-Prolog](properties/reports/wide-replay-five.json)
and [both Swift frontends, V and Zig](properties/reports/wide-replay-recheck.json)
then matched all 80 histories on recheck. The first five also matched the
[1,296 earlier scalar probes](properties/reports/scalar-tapes-five.json) each.

Free Pascal went from [0](properties/reports/wide-replay-pascal-before.json)
to [80](properties/reports/wide-replay-pascal.json) complete histories and
matched the [same scalar suite](properties/reports/scalar-tapes-pascal.json).
The nested suffix comparison checks declared records against identical
trailing bytes. [37 paths](properties/reports/wide-tail-many.json) and
[Free Pascal](properties/reports/wide-tail-pascal.json) matched all 80.
The [earlier Pascal worker](properties/reports/wide-tail-before.json) rejected
even the unchanged control. Its malformed cases remain untested.

These results compare final events, tagged integers, constraints and signed
choice bytes after decompression. They leave compressed byte identity, general
shrinking and the native Rattle path open.
This campaign supplements the ranked catalog. See the
[reproduction commands](properties/README.md#replay-a-wide-integer-after-editing-a-property).

### Compressed recording boundaries

Of [39 paths](properties/reports/wide-streams-before.json) on 1272a58,
32 matched all 80 five-probe histories. Ada lacked replay. Blood, Clever,
Dart, Logtalk, SWI-Prolog and V disagreed on checksum completeness or the
end of the first stream. [All seven](properties/reports/wide-streams-seven.json)
matched on 0ffc20e with hegeltest 0.6.1 and libhegel 0.53.8.

Ada also moved from zero complete [original](properties/reports/wide-replay-ada-old.json)
and [nested](properties/reports/wide-suffix-ada-old.json) histories to 80 each.
All seven changed paths matched the [ten original checks](properties/reports/wide-original-seven.json),
[nested records](properties/reports/wide-suffix-seven.json) and
[1,296 scalar cases](properties/reports/scalar-tapes-seven.json) per path.
See the [separate stream command](properties/README.md#check-the-end-of-a-compressed-recording).
These probes cover deterministic V1 integer tapes. Nondeterministic replay
and compression byte identity remain outside this comparison.

### Legacy integer sign and Fortran replay

The [initial comparison](properties/reports/legacy-sign-before.json) covered
140 schedules per path. Free Pascal and 38 other paths matched. Fortran
initially lacked replay, then [matched all 140](properties/reports/legacy-sign-fortran.json)
on 18076e7. After removing duplicate inputs and adding more generated words,
[40 paths](properties/reports/legacy-sign-expanded.json) each matched all
274 distinct schedules on f9bcca8 with hegeltest 0.6.1 and libhegel 0.53.8.
These are 137 paired patterns and 1,370 probes per path, including the
control. The campaigns overlap and do not add to the ranked catalog.

Fortran also moved from zero to 80 complete histories in each existing subset.

| Subset | Before | Recheck |
| --- | --- | --- |
| Original integer replay | [0](properties/reports/wide-original-fortran-old.json) | [80](properties/reports/wide-original-fortran.json) |
| Nested choices | [0](properties/reports/wide-suffix-fortran-old.json) | [80](properties/reports/wide-suffix-fortran.json) |
| Compressed streams | [0](properties/reports/wide-streams-fortran-old.json) | [80](properties/reports/wide-streams-fortran.json) |

The [1,296 scalar controls](properties/reports/scalar-tapes-fortran.json)
also matched. These results cover single-choice replay and leave general
shrinking, generation outside the native range and multiple draws open.

### Unused legacy choices and COBOL

The [first run](properties/reports/legacy-tail-before.json) on 39cafee
checked 41 paths with hegeltest 0.6.1 and libhegel 0.53.8. Forty passed
all 274 schedules. COBOL initially rejected the control so the two invalid
probes stayed untested. The [COBOL recheck](properties/reports/legacy-tail-cobol.json)
on 23267f4 matched every case. This comparison reuses the original signedness
schedules. It adds a second record and varies whether it belongs to the list.

| COBOL subset | Before | Recheck |
| --- | --- | --- |
| Signed and unsigned legacy tags | [0](properties/reports/legacy-sign-cobol-old.json) | [274](properties/reports/legacy-sign-cobol.json) |
| Original integer replay | [0](properties/reports/wide-original-cobol-old.json) | [80](properties/reports/wide-original-cobol.json) |
| Nested choices | [0](properties/reports/wide-suffix-cobol-old.json) | [80](properties/reports/wide-suffix-cobol.json) |
| Compressed streams | [0](properties/reports/wide-streams-cobol-old.json) | [80](properties/reports/wide-streams-cobol.json) |

The [scalar comparison](properties/reports/scalar-tapes-cobol.json) matched
all 1,296 probes. Rechecking all 1,020 ranked programs changed no results.
The [COBOL notes](implementations/cobol/NATIVE.md) give the separate limits for
generation, replay and affine maps. The GnuCOBOL runtime warned that it
loaded an older libxml version than the one used at build time. This
worker uses no XML and completed all requests.

### Choice order and Lira replay

The [initial comparison](properties/reports/choice-kind-before.json)
at 80471ae covered 42 worker paths with hegeltest 0.6.1 and libhegel
0.53.8. All 41 existing decoders matched the 20 type and order cases.
Lira initially rejected the integer controls. Its [new decoder](implementations/lira/replay.fi)
[matched all 20](properties/reports/choice-kind-lira.json) on 649a6df.

| Lira replay subset | Before | Recheck |
| --- | --- | --- |
| Legacy sign | [0](properties/reports/legacy-sign-lira-old.json) | [274](properties/reports/legacy-sign-lira.json) |
| Unused legacy choices | [0](properties/reports/legacy-tail-lira-old.json) | [274](properties/reports/legacy-tail-lira.json) |
| Original integer | [0](properties/reports/wide-original-lira-old.json) | [80](properties/reports/wide-original-lira.json) |
| Nested choices | [0](properties/reports/wide-suffix-lira-old.json) | [80](properties/reports/wide-suffix-lira.json) |
| Compressed streams | [0](properties/reports/wide-streams-lira-old.json) | [80](properties/reports/wide-streams-lira.json) |

The [scalar suite](properties/reports/scalar-tapes-lira.json) matched all
1,296 probes. The 1,020 ranked programs retained the same results. See
[Lira's device boundary and limits](implementations/lira/NATIVE.md).

The unchanged Rattle compatibility build matched [10 of 20](properties/reports/choice-kind-compat.json).
It matched [all ten raw](properties/reports/choice-kind-compat-raw.json)
cases and [no compressed](properties/reports/choice-kind-compat-compressed.json)
cases. The [compatibility flag](implementations/rattle/worker/src/blob.rs)
omits zlib decoding. The native Rattle compiler and contracts were not
exercised by this comparison.

### Copying mapped integers inside tuples

The [four variants](properties/mapped_products.py) exercise flat, nested
and Boolean-containing tuples across budgets of 11–32. The first ten
callbacks isolate fresh generation. Later callbacks can expose a copy
even when a constant map conceals the value from the property.

Of [42 native paths](properties/reports/mapped-before.json), 35 matched
all 96 histories. Ada, COBOL, Dart, Fortran, Lira, Pascal and Smalltalk
accepted the 24 plain histories and errored on the other 72.
[All seven](properties/reports/mapped-seven.json) matched those 96 and
64 additional histories after the changes. The [other 35](properties/reports/mapped-repeat.json)
also matched the 64 fresh histories. [Rattle compatibility](properties/reports/mapped-compat.json)
is reported separately. Native Rattle and original bindings were unmeasured
in this comparison. Only the existing six ranked cases for `affine-copies`
affect scores here. The supplemental traces cover generation on intervals
of at most 256 values. Shrinking and replay need separate evidence.

### Replaying a pair after changing the formula

The [initial run](properties/reports/tuple-replay-before.json) covers 17
mapped tuple failures. The [recheck](properties/reports/tuple-replay-after.json)
adds 12 fresh seeds. The Python engine, Python frontend and Dart worker each
matched 29 recordings under eight variants. These are supplemental replay
checks. The reference performed the shrinking. No native shrinking score
or retry guarantee for other ports follows from these results.

### Shrinking price pairs before replay

[Pair shrinking](properties/reports/pair-shrink.json) retains 29 historical
traces and adds 47 and 154 distinct inputs from two Hegel runs. Both native
Python paths and the unmodified wheel matched all 230 histories. Seven
programs passed within their budgets. Of 223 failures, 215 accepted at least
one shrink and 20 had an interrupted draw. These subsets overlap. The two
native paths also replayed every failure under both predicates. The
[earlier workers](properties/reports/pair-shrink-before.json) could not
shrink these pairs. This supplemental result covers equal symmetric bounds
and two raw integer fields. It does not change the ranked scores.

### Unequal pair domains

[The saved programs](properties/reports/unequal-pairs.json) add 277
distinct requests disjoint from the 230 signed histories. Both native
Python paths and the unmodified wheel matched 8,774 shrink attempts across
the run. Of 274 failures, 28 had two interrupted probes each. Three
programs passed within budget. Both native Python paths and Dart matched
all five replay checks per failure. Dart matched 199 of 274 previously.
[The earlier comparison](properties/reports/unequal-pairs-before.json)
uses the same ordered inputs. These are supplemental checks. Unequal
signed lower bounds, general tuples and longer compressed Dart bodies
still need coverage.

### Exact V1 replay across integer widths

The [width comparison](properties/reports/recording-widths.json) gives
42 worker paths the same 597 integers in both raw and compressed form.
24 matched every byte, 17 matched every event and decoded choice with
some different envelopes, and Clever rejected 28 cases. Native Rattle
was unmeasured. The [initial results](properties/reports/recording-widths-before.json)
retain 39 complete counts. Ada blocked at input 465, and the interrupted
collector did not preserve totals for Fortran and Lira. The [distance
checks](properties/reports/recording-widths-distance.json) cover the 22
updated encoders separately. CI regenerates both sample hashes, reruns
both Python paths and checks all saved counts and witness indices. No
ranked properties changed. Bodies over 1,024 bytes and unusual Huffman
trees remain outside the evidence here.

The [decimal comparison](properties/reports/recording-widths-decimal.json)
then checked 16 signed inputs on all 42 paths. Odin returned correct
callbacks but changed two payloads. Clever had already fixed its decimal
parser. Both paths passed the [decimal recheck](properties/reports/recording-widths-recheck-decimal.json),
[597 width cases](properties/reports/recording-widths-recheck-all.json)
and [seven distances](properties/reports/recording-widths-recheck-distances.json).
With these results substituted for the same inputs, 26 of 42 paths match
every byte on the width sample and 26 on the decimal sample. The remaining
16 preserve every event and payload in both samples. Distance coverage
is limited to 24 paths. The site retains the older reports separately.

### Sign extension across long matches

At `4ea2eda`, Blood, Haskell, Lean, Nim, both OCaml paths, both Swift
paths, V and Zig extended their short encoders through 1,024 bytes.
Each matched [597 width inputs](properties/reports/recording-widths-extended-all.json),
[16 decimal inputs](properties/reports/recording-widths-extended-decimal.json),
[seven distances](properties/reports/recording-widths-extended-distances.json)
and [36 sign and distance combinations](properties/reports/recording-widths-extended-signed-distances.json).
Each standalone verifier also matched 739 histories, 25,261 callbacks
and 198 replays with no skips.

For the [signed distance law](properties/README.md#signed-distance-and-sign-extension),
the [first run](properties/reports/recording-widths-signed-before.json)
had 26 paths matching all 36, ten matching eight and six matching zero.
With the ten rechecks, 36 of 42 now match every byte on this subset and
on both the width and decimal samples. Ada, COBOL, Fortran, Lira, Pascal
and Smalltalk matched the events and payloads but used different envelopes.
The standalone seven-distance subset now covers 34 paths. Native Rattle
remains unmeasured here.

### Saving a byte versus breaking even

A [40-integer boundary check](properties/reports/recording-widths-edges-before.json)
varied the length of the low repeated bytes while holding signed width
fixed. The reference saved raw bytes in 26 cases where compression cost
space and in all eight ties. Six recordings saved space. Before the fix,
Ada, COBOL, Fortran, Lira, Pascal and Pharo each preserved all choices
but missed those six envelopes.

The [combined comparison](properties/reports/recording-widths-suite.json)
at `f5d563d` ran 696 distinct integers in both forms on each of 42 worker
paths. All 58,464 responses matched the expected callback, choice bytes
and exact recording. Native Rattle was unmeasured. The
[raised-threshold check](properties/reports/recording-widths-raised.json)
at `a17ce23` reused the 40 boundary inputs. All 42 paths preserved the
recording and reported a pass in both forms. The six updated writers also
matched 64 Hegel-generated inputs at seed 719391472, including 63 outside
the suite. See [commands](properties/README.md#when-compression-breaks-even).

These are supplementary replay measurements for one consumed integer
and bodies up to 1,024 bytes. They do not establish generation, shrinking,
arbitrary Huffman tables or multi-choice equivalence. The six writers
keep raw bodies outside their supported range. Pharo's standalone verifier
matched 327 histories and skipped 412. The other five new encoders were
checked through native tests and worker replay, without claiming the
standalone corpus for those ports.

### Fixed integer list replay and compression

With hegeltest 0.6.1 and libhegel 0.53.8, [list_prefix.py](properties/list_prefix.py)
varies list length (2–10), the position where reading stops, the legal maximum,
the failure window and whether the recording is compressed. Nine probes include
empty consumption, a wrong type just beyond the prefix, missing input and a
narrower bound. The 24 [initial tapes](properties/reports/list-prefix-main.json)
include nine boundary cases and 15 generated examples (seed 8421831).
The [fresh batch](properties/reports/list-prefix-fresh.json) uses seed 8422399,
omitting the shared minimal example. All 42 measured paths matched 432 checks
in each batch at 5c5a9fa, up from [32 paths](properties/reports/list-prefix-before.json)
on the first batch at c3593b8. The counts include expected refusals. They
do not cover variable length generation, general shrinking or native Rattle.

A [separate 64-item signed recording](properties/reports/long-list-recording.json)
exposed 39 encoding differences and one error. [Four reruns](properties/reports/long-list-recording-recheck.json)
at 3979e33 matched after length limiting in Python (both paths), Dart and COBOL.
These supplemental checks leave the ranked property totals unchanged.

### Signed list replay under a changed predicate

The [signed-list comparison](properties/README.md#replay-signed-lists-across-a-compression-boundary)
uses hegeltest 0.6.1 and libhegel 0.53.8. The six paths in the
[early sample](properties/reports/signed-lists-before.json) each differed on
nine encodings. Three lists triggered the mismatch, each in three replay modes.
All 31 single deletions from the reduced example matched on those paths.

At 88c0952, [20 of 42 paths](properties/reports/signed-lists.json) matched
all 171 requests. At c37ca4b, 30 matched all 171 on both
[seed 8423121](properties/reports/signed-lists-recheck.json) and
[seed 8423129](properties/reports/signed-lists-alternate.json). The batches
share the 33 regression and deletion cases and the simplest generated list.
They cover 80 distinct lists. The 240 refusals in the first full run are
resolved on these inputs.

C#, F#, Haskell, Lean, both Swift paths, Blood, Odin, V, Clever, Smalltalk
and Ada differed at c37ca4b in compressed bytes on nine requests in the first
batch and six in the second. All callbacks and decoded choices matched on
both reruns. These are unranked checks of fixed-list replay within a single
1,024-byte block. They do not establish generation or shrinking equivalence.

### Signed prefix and historical replay

At 9273d6e, [all 42 measured paths](properties/reports/signed-battery.json)
matched all 802 requests per path. This closes the discrepancies in the
signed-list samples above. The reference used hegeltest 0.6.1 and libhegel
0.53.8. [Run the comparison](properties/README.md#replay-a-different-number-of-signed-readings)
to reproduce the checks.

| Subset | Requests per path |
| --- | ---: |
| Original 64-item recording, original threshold | 1 |
| Both signed-list batches with their historical input hashes | 342 |
| Both prefix batches with new lengths, bounds and upper cutoffs | 456 |
| Reduced 36-item prefix with three replay changes | 3 |

In the [early prefix run](properties/reports/signed-prefix-before.json),
Blood and Clever each matched 221 of 228 requests. The 93-item recording at
index 41 matched at full length. Replaying only the first 50 exposed different
compressed bytes on both sides of the upper failure cutoff. The native tests
preserve a 36-item reduction. The repairs limit the DEFLATE header alphabet
to seven bits and redistribute overlong codes.

The corpus and self-hosted tests remain separate. In this round the Lean
checker used dynamic linking to the Lean runtime locally. Smalltalk's standalone
verifier matched 327 histories and skipped 412. The 42 paths exclude native
Rattle. Repeating earlier requests does not increase the ranked property count.
No claim about general list shrinking or arbitrary multiblock recordings
follows from this replay comparison.

## Signed lists with optional stops

All 42 measured paths matched [batch A](properties/reports/variable-markers.json)
and [batch B](properties/reports/variable-markers-fresh.json), 432 requests
each, and the [21 earlier marker checks](properties/reports/list-markers-expanded.json).
The [ten changed readers](properties/reports/variable-markers-fixed.json)
also retained their fixed-length results. Generation and shrinking require
separate evidence. These supplementary checks do not affect ranks.

The [initial size comparison](properties/reports/marker-sizes.json) and
[six reruns](properties/reports/marker-sizes-recheck.json) exposed
107 differences in saved bytes and 32 errors. The [combined comparison](properties/reports/marker-battery.json)
repeats those 672 requests with 584 exact results, 88 encoding differences
and no errors. Four all-zero lists now match on all 42 paths. Across the
full 92 requests per path, 16 paths match every check. The remaining
26 return the expected choices and verdicts with some different encodings.
See F261–F263 and the [reproduction instructions](properties/README.md#how-many-entries-fit-in-the-same-space).

## Distant copies in signed recordings

The [extended comparison](properties/reports/marker-extended.json) keeps
the previous 92 requests and adds 72 checks over repeated groups of four
readings. It verifies the reference distance codes, a shortened replay and
a changed failure threshold. The size subset then had 638 exact matches out
of 672, with 34 differences in saved bytes. Across all 164 checks, 32 of
42 paths match everything. The other ten paths have 1,094 encoding
differences. All 6,888 requests match on events and decoded choices.

The ten affected paths were Blood, Clever, Haskell, Lean, Nim, Odin, Smalltalk,
both Swift APIs and V. These supplementary results do not change ranks.
See F264 and the [distance examples](properties/README.md#how-far-back-can-a-recording-copy).

## Replaying the worker’s own recording

At a89fa0f the [repeat comparison](properties/reports/marker-recheck.json)
matched the previous request hashes and all 6,888 responses. That closes
the 1,094 saved-byte differences above for the tested inputs.

The [chained comparison](properties/reports/marker-chain.json) adds
12 recordings with seven steps each, including replay after an expected
error. All 42 paths matched all 84 steps. Of the 3,528 requests, 504
required a rejection because the saved list was too short. These compare
rejection behavior, without requiring identical error messages.
See [the procedure](properties/README.md#can-a-discarded-reading-come-back)
and F265. These tests exercise replay only. The Pharo standalone fixture
run still skips 412 histories, and the single-block checks do not establish
general compression or multi-block compatibility.

## Changing units and shrinking in Pharo

The [affine history comparison](properties/README.md#does-changing-units-change-the-smallest-failure)
tests five stages with a common example and two sets of 16 generated
programs. On 3179ee1, 34 of 42 worker paths matched all stages, up from
33 in the original batch. All 42 matched replay with both predicates.
SWI-Prolog and Logtalk also matched the shorter passing history.
Ada, COBOL, Dart, Fortran, Lira and Pascal rejected all three generation
requests. A worker error gives no evidence about its shrink order.
The comparison leaves the scored property set unchanged.

Pharo 13.1 now matches 739 frozen histories, 25,261 callbacks and 198
failure replays, clearing the earlier 412 skips. The
[guide](implementations/smalltalk/README.md) follows an integer and a
list through the search. F266 and F267 describe errors found outside
the frozen histories. All six reduced cases and 128 original inputs
from those batches matched after repair.

The [broader recheck](properties/reports/pharo-survey-recheck.json)
matched 1,284 of 1,404 inputs in the first 117 families. The other 120
were unsupported requests across character filters, fixed pairs, counted
and sized draws and cloned streams. The initial exploratory run was
stopped during the clone families. Later families remain outside this
comparison. See [inputs and controls](properties/README.md#what-does-a-successful-pharo-run-cover).

The [stream recheck](properties/reports/stream-28.json) retains the
original 24 examples and adds four reduced clone requests. Of 42 paths,
33 matched all 28. The eight paths missing affine generation above and
Pharo returned worker errors. The historical matrix keeps its original
input file and digest.

## Delaying the first failing pair

The [two-window comparison](properties/README.md#when-do-two-different-failures-shrink-to-the-same-pair)
uses 24 distinct programs across two batches. All 42 paths reopened
the minimum and passed the changed predicate. Of those, 34 also
matched the generation and shrink histories. Ada, COBOL, Dart, Fortran,
Lira, Logtalk, Free Pascal and SWI-Prolog returned worker errors on
all three generation stages.

At c0717d2 Pharo matched 605 historical pair histories and all 337
recordings under both predicates. The other 268 cases had no failure
to replay. It also matched 128 new fixed-pair and 128 character-filter
histories. The same 117-family survey improved from 1,284 to 1,332
matches out of 1,404. Counted draws, sized draws and four clone families
still return 72 worker errors. The [guide](implementations/smalltalk/README.md)
shows the two different searches and a custom alphabet.

## Counted replay and child streams

At e6bbd85, Pharo matched all six inputs in each of the 170 ranked
families, up from 29 complete families. The separate 117-family survey
matched all 1,404 inputs. See the [native checks and limits](implementations/smalltalk/NATIVE.md)
and [reproduction commands](properties/README.md#recheck-the-pharo-workers).
The reducers specialize in count-only predicates and selected branch
layouts. The samples cannot establish general shrink equivalence.

The [counted replay comparison](properties/README.md#when-does-a-reading-become-a-count)
now matches every stage on 20 of 42 paths. Pharo rejects removed
predicates (F268). Java and TypeScript accept short recordings at
larger maxima while keeping their generation limit of 65 (F269).
Fourteen paths pass the small examples but reject some larger maxima.
Eight more reject counted replay even on the opening example. Later
checks that depend on an unavailable recording are untested.

### Wide maxima on short recordings

At [87625b8](https://github.com/yrashk/aufheben/commit/87625b8), the
[eight-step comparison](properties/README.md#when-does-a-reading-become-a-count)
advanced from 20 to 34 of 42 paths. The same 34 matched both batches of the
[nine-step division and truncation check](properties/README.md#can-a-short-recording-outlive-the-generation-limit).
The repaired paths include both C++, OCaml, Rust and Swift frontends,
C#, F#, Haskell, Lean, Odin and Zig. Each passed 739 fixture histories,
198 failure replays and both historical counted replay suites.

Ada, COBOL, Dart, Fortran, Lira, Logtalk, Pascal and SWI-Prolog still
reject the first counted read. The repairs leave generation limits in
place. The new samples exercise short suffixes only. For example, Zig
still limits the actual sequence to 127 readings.

### Counted replay on all 42 measured paths

At 335c9c0, Ada, COBOL, Dart, Fortran, Lira, Logtalk, Free Pascal and
SWI-Prolog gained native counted replay. These eight matched the four
previously unsupported batches and the historical original and reduced
recordings. All 42 paths matched both new [count edits](properties/README.md#can-adding-a-reading-invalidate-an-earlier-one)
including the changes to the upper failure threshold. Six paths also
needed a correction for missing scalar predicates (F268).

[Longer recordings](properties/README.md#how-many-readings-fit-in-a-recording)
still reach six storage limits. At 0be65f2, Dart and Free Pascal matched
all ten sampled lengths through 1,024, including the compression boundary
at 584 readings (F270). At that revision the eight new paths still needed counted generation
and shrinking. The replay results do not cover those capabilities.

### Long counted recordings

At 7b75729 all eight paths from the earlier [capacity comparison](properties/README.md#how-many-readings-fit-in-a-recording)
matched all ten lengths through 1,024 readings. We then varied the
width of the readings and the distance between repeated values across
all 42 paths. On the original batch four paths matched every step.
Thirty differed only in compression. Seven refused valid recordings,
and Pharo did both.

At 831279a, all 42 matched the [five-step replay comparison](properties/README.md#do-long-recordings-survive-a-change-of-limits)
on both seeds and both fixed distance witnesses. The two seeded batches
share six of their ten cases. The tests include an 8,192-byte body
and a repeated reading 8,171 bytes away. These results cover replay.
They leave open longer recordings, arbitrary compression patterns and
counted shrinking in the eight newer paths.

### Counted generation across a change of budget

At 941f2bb eight workers refused all 66 requests in the first
[schedule comparison](properties/README.md#what-changes-after-ten-passing-samples).
At a2f281b all 42 tested paths matched both seeded batches, including the
early filter stop, changes of count and shared bounds. Rattle was outside
the run. All eight changed paths also matched 192 historical programs
from [Pharo's sample](properties/reports/pharo-counted.json).

Rerunning all 1,020 matrix inputs per changed worker added three complete
families to each path. Each family has six cases. The schedule comparison
adds no points of its own.

| Native path | Before (of 170) | After (of 170) |
| --- | ---: | ---: |
| Ada, Fortran, Free Pascal (each) | 26 | 29 |
| GnuCOBOL | 11 | 14 |
| Dart | 40 | 43 |
| Lira | 9 | 12 |
| SWI-Prolog and Logtalk (each, shared engine) | 43 | 46 |

The common generation sample uses zero-based counts through 32.
For seed 0, maximum 8 and eleven passes, the tenth count of four
grows to eight. The eleventh callback must retain four readings and
draw four fresh ones. The same seed with shared bounds keeps a count
of four. The test checks both traces. All eight still need general
counted failure histories and shrinking. SWI-Prolog and Logtalk also
match some inputs in threshold families where no failure occurs.

### Empty samples as counted counterexamples

At d687b26 all 42 tested paths matched the [empty sample comparison](properties/README.md#why-does-a-shrink-attempt-stop-at-sixteen-readings)
on both seeds. Rattle was outside this comparison. At e583786 six of
the eight paths in the before run returned errors on every request.
SWI-Prolog and Logtalk matched 15 of 64 each, all from one-case budgets
where the first positive count passed.

Each of the eight now matches all six matrix cases for `counted-zero`
and all six for `counted-continuation`. After rerunning the 1,020 inputs
per worker, Dart matches 45 complete families, Ada, Fortran and Free
Pascal 31 each, GnuCOBOL 16, Lira 14 and the two paths sharing the
SWI-Prolog engine 48 each. The `counted-filter-window` results remain
partial. These eight still need shrinking where zero passes and the
smallest failure must keep one or more readings.

Testing replay separately found that Lira refused a valid zero count
when a divisibility filter was present (F272). Checking the recorded
count fixed 22 failure replays and their 22 changed predicates.

### When the smallest failure contains one reading

At 977702d all 42 tested paths matched both batches of the
[one-reading comparison](properties/README.md#is-a-zero-reading-the-same-as-no-readings).
Rattle was outside the run. Before the change, six of the eight newer
paths declined every request. SWI-Prolog and Logtalk matched 15 passing
histories each. At seed 2 with a maximum of four, the same initial
failure and final recording conceal 90 additional interrupted attempts
when the reading limit depends on the count.

All eight matched 368 generated histories and one reduced regression,
291 exact failure replays and 291 changed predicates per worker. The
1,020-input matrix rerun added `counted-one` to each. Dart now matches
46 complete families, Ada, Fortran and Free Pascal 32 each, GnuCOBOL 17,
Lira 15 and the two paths sharing SWI-Prolog 49 each. The one-reading
reducer covers unfiltered maxima through ten. These eight still need
larger failure minima and filtered positive failures.

### Pairs and filtered failure intervals

At b1d9ea2 all 42 tested paths matched both batches of the
[pair comparison](properties/README.md#did-one-reading-pass-or-did-the-filter-skip-it).
Rattle was outside the run. At f042a63 six newer paths declined all 48
requests. The two paths sharing SWI-Prolog matched 18 each. The pair law
checks the difference between a passing singleton and a rejected one.
It also compares two equivalent failure intervals under an even-count
filter and a third interval that cannot fail.

All eight now match the six ranked inputs in each of `counted-two` and
`counted-filter-window`. After rerunning all 1,020 inputs per path,
Dart matches 48 families, Ada, Fortran and Free Pascal 34 each, GnuCOBOL
19, Lira 17 and the two paths sharing SWI-Prolog 51 each.

All eight matched 36 earlier one-reading histories, 15 two-reading
histories and the same 975 replay checks in both runs. These overlapping
checks add no points. The common pair comparison covers upper count
bounds through ten. Failures requiring three or more readings and
element-dependent predicates remain open on the eight newer paths.

### Retain three through ten readings

[The group comparison](properties/count_groups.py) varies failure windows,
filters and shared bounds. In the first batch, six of the eight newer
paths matched no requests and two matched seven. At 896fb6b all 42 local
paths matched both 48-request batches, with 72 distinct requests overall.
The eight updated paths replayed all 41 failures in the first batch with
exact bytes before and after changing the failure interval. They also
matched all 64 earlier histories and 975 recording checks each.

The 1,020-input matrix added ten matched families per updated path.
SWI-Prolog and Logtalk each match 61 of 170, Dart 58, Ada, Fortran and
Free Pascal 44 each, GnuCOBOL 29 and Lira 27. The group comparison adds
no extra points. Positive failure minima with maxima above ten remain
open on these paths.

### Reuse a packet under a different predicate

[The total comparison](properties/count_totals.py) exercises a separate
replay rule, `counted-sum`. Only the readings contribute to the total.
The familiar `counted` rule still tests length. Both rules consume the
same leading count and recompute the allowed range of each reading.

At a423b59, all 42 local paths restored the length failure and returned
an error on the first switch to a sum. The next five steps depended on
the missing recording and stayed untested. All 42 also returned errors
when restarting directly from a full packet under the new rule.

At 421b9db each path matched 128 steps in each of two batches. The 32
chains include 26 distinct packets. They exercise an empty packet,
nonempty zero totals, totals equal to the count, trailing choices,
pass and fail windows, divisibility and changes to the shared limit.
The previous count-edit comparison still matched 96 steps per path.
Rattle runs separately and was outside both comparisons.

This supplements the matrix without adding points. The next gap is
generation and shrinking when a shorter packet changes the total.

### Generate the first failing total

With seed 42, the eighth packet totals twelve. A meter that trips at
eleven or more stops there. A meter that trips only at ten keeps going.
On packet eleven, copying a one over a zero raises the previous total
from nine to ten. [Try both rules](properties/README.md#which-packet-first-crosses-the-limit).

At 89b07eb, all 42 local paths returned errors on all 72 generation
requests. At 97fcd56 each matched both the original batch and a fresh
batch. The [schedule comparison](properties/total_schedule.py) tests
individual and shared limits, divisibility filters, maxima from one to
ten and budgets from one to 24. Each batch produced 40 passes, 28
failures and four filter health checks. Together they cover 113 distinct
requests. Rattle runs separately.

The check requires the same choices through the first failure, four
unreported confirmations and one final callback. Each path then
[replayed all 56 failures](properties/reports/total-schedule-replay.json)
with exact bytes. Moving the failure window above the recorded total
made every replay pass. This comparison adds no ranking points.
Generation requires `shrink: false` here. Shrinking a packet while
preserving a failing total remains open.

### Shrink a packet when zero still fails

[The empty-total comparison](properties/total_empty.py) shares the
[empty-count schedule](properties/count_empty.py) and changes what the
predicate measures. The first three subsets start empty and vary the
failure window and filter. The fourth starts with a random packet.
The common validator checks each choice against its current bounds,
including partial draws when the packet cannot be completed.

At b68021c all 42 local paths returned errors on the initial 64 requests.
At a79f949 all matched both batches of 64, covering 94 distinct requests.
Each path reported 2,358 interrupted probes, 126 failing probes, 47
passing probes and 29 rejected probes across both batches. All final
tapes were `[0]`. Rattle runs separately. This adds no ranking points.

Odin and the adapted C++ observer initially dropped the count from
interrupted probes. [The reduced examples](properties/reports/total-empty-witnesses.json)
use seed zero and a maximum of three. With a budget of one the runner
starts at `[3, 0, 0, 2]`. With two it starts at `[0]`. Both eventually
request two readings with none left. Reporting `[]` loses the count.
The expected partial tape is `[2]`. Lower maxima miss this interruption.

[Run the comparison and replay checks](properties/README.md#why-keep-searching-after-reaching-zero).
The tested maxima extend to ten for random starts and 65 for empty starts.
Positive minimum totals, including the exact-ten example, remain open.

### Preserve a signal while shortening the packet

[The unit-total comparison](properties/total_unit.py) asks when a shorter
packet still fails. A generation-only scan selects packets whose first
reading is one. Fail on any positive total, then cap that window at the
original sum. Compare the same generation prefix and every attempt to
reduce it. [Follow five attempts](properties/README.md#which-reading-broke-the-silence)
for seed 42, maximum two and a budget of 16.

At 645001e all 42 local paths returned errors for the 32 initial requests.
At d79afc5 each matched both batches. They cover 50 distinct requests
in 64 runs. On 46 runs the runner accepted a shorter packet. The other
18 already had one reading. Narrowing the window changed 66 verdicts
without changing which probes the runner accepted. Shared limits and
incomplete tapes produced 3,936 interrupted attempts per path.

[Replay](properties/reports/total-unit-replay.json) checks the exact
recording and moves the failure window to two. The same tape must now
pass. The earlier empty-total comparison still covers failures at zero.
Rattle runs separately. This subset adds no ranking points.

The tested range is unfiltered, with maximum count and reading from one
through ten. Seed 275 with a maximum of ten and budget one gives readings
of seven, three and three. The first reading must change to reach one.
That reduction and failures requiring several readings remain open.

After committing the workers, a [third batch](properties/reports/total-unit-holdout.json)
with seed `6614336215161530687` matched on all 42 paths. Twelve requests
repeat the fixed examples. The remaining 20 are new. This extra run
compares generation and shrinking separately from the two replay batches.

### Lower the surviving reading

[Follow both searches](properties/README.md#can-seven-shrink-to-one).
With seed 275, the packet shrinks from three readings (7, 3, 3) to
one (7), then to one (1). With seed 8423675 the same improvements
hide a different search. The initial count of seven lets the runner
predict that a count of seven alone needs more choices. It avoids
two interrupted callbacks. Both use budget one and fixed limits 0…10.

At d9d7caa all 42 measured paths rejected all 32 requests in the
[initial comparison](properties/reports/total-lower-before.json).
After 4896447 they matched the [larger-reading comparison](properties/total_lower.py)
at seeds 8423331 and 8423332, including 104 interrupted attempts per
path across the two batches. Of the 64 runs, 24 began with a single
reading. The remaining 40 required both improvements.

[Every value](properties/total_values.py) from two through ten also
faced a matching count and a different count at seed 8423333.
Across all three batches, 100 comparisons per path cover 86 distinct
requests. Capping the failure window changed 76 verdicts without
changing which probes improved the example. All 42 paths matched
[exact replay](properties/reports/total-lower-replay.json) and the
changed predicate on all 100 recordings.

This extends the unfiltered threshold-one comparison to positive first
readings with upper bounds through ten. Seed 2 with fixed bounds 0…10
and budget one starts with zero, so the failure disappears if we keep
only the first reading. That case, larger thresholds and filters remain
outside this subset. Rattle runs separately. No ranking points change.

### From a manual exercise to a callback test

Each API in the [catalog](docs/ports.json) has a two-example manual.
The [edition-one task list](implementations/manual-tasks.json) records
12 capabilities identified while writing the manuals and four follow-up
checks for dependent counts. The [manual audit](docs/manuals.py) checks
each task's public example and native regression. This is separate from
the worker rankings. A matching text fragment cannot prove an API works.

- The [Julia comparison](properties/julia_callbacks.py) feeds 20 scalar
  searches into [the public callback test](implementations/julia/test/callback.jl).
  Each call in order, the reduced value and the blob agreed with the oracle.
  That result covers the four bounded intervals in the comparison.
- Seed 275, budget one, count 0…10 followed by that many readings
  in 0…10 gives `[3,7,3,3]`. If every nonempty packet fails, a zero
  count would lose the failure. Fortran, Free Pascal, Julia and Nim each
  reduced their public callback to `[1,0]`. The reference made 68 calls
  and saved `AAIAAAAACgEAAAABAAoBAAAAAA==`. The native checks establish
  the witness, without asserting agreement on all 68 calls.
- For the [lift property](implementations/prolog/README.md), the Prolog
  and Logtalk reducer reached the same trip and recording in 16 callbacks
  as the pinned runner reached in 4,822. The search schedule is still
  different. See [the comparison](implementations/prolog/MAINTENANCE.md#reducing-a-callback-failure).
- The [Rattle test](implementations/rattle/src/tests.rs) calls the public
  integer runner. Its local bisection has a different probe order. The
  rustc compatibility run exercises the executable subset. The separate
  Rattle workflow checks the native target and proof obligations.

Future editions should continue to challenge the documented APIs with
real properties. A reduced example must still fail when replayed and
the repaired predicate must accept it. Prioritize generalizing the local
reducers to the pinned scheduling rules, including interrupted attempts
and dependent intervals. Preserve separate results for the original
implementations and the native APIs.

### Fresh readings after a shorter count

[Julia's public callback](implementations/julia/examples/quiet.jl) now retries
the suffix when lowering a small selector shortens the input. At seed 7
and budget one the original two readings are zero and one. Keeping the
first alone passes. A fresh one fails. The [comparison](properties/julia_callbacks.py)
checks ten final witnesses and recordings plus unchanged and changed
replays. All ten agreed. The other 20 scalar searches retain the stronger
callback-order check. These API checks add no ranked families.

### Filter budgets and partial progress

[filter_budget.py](properties/filter_budget.py) checks bounded integer
generation against hegeltest 0.6.1 and libhegel 0.53.8. The
[health check](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L165-L195)
can fire at nine accepted examples and 50 rejections. At ten accepted
examples it stays silent even as rejections climb past 50. Suppression
leaves the [separate stopping limit](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L1330-L1339)
in force. Seed 7, bounds 1 through 1,000 and divisor 1,000 give two
successes and 659 rejections for a budget of eleven. The runner reports
pass. With zero successes it reports unsatisfiable after 459 rejections.

The [before report](properties/reports/filter-budget-before.json) combines
the separate pre-change C measurement with the other 44 paths at 3aa040d.
The two invocations shared identical inputs and oracle hashes and agreed on
all five overlapping controls. C, Dart and Lira lacked filter support.
At 61daae5 the [repeat](properties/reports/filter-budget.json) and
[fresh run](properties/reports/filter-budget-fresh.json) use seeds 935507
and 935511 with 32 shared anchors and 96 distinct generated requests.
See the [commands and subsets](properties/README.md#when-does-a-filtered-run-finish).
All 45 measured paths matched every trace in both batches.
This supplemental law covers generation without shrinking. Rattle remains
unmeasured here. In the ranked matrix C, Dart and Lira each gained the
existing sparse and exhausted families on the unchanged 1,020 inputs.

The [19 original bindings](baselines/samples/filter-budget/) ran the first
batch through their pinned versions. Of 1,520 requested callback and status
comparisons, 1,216 matched, 144 differed, 40 raised errors and 120 were skipped.
These include historical differences in sampling and rejection limits.
The [baseline notes](baselines/README.md#filter-budgets) describe the errors
and skips. The original comparison omits internal choice nodes.

### Filtering after a projection

The [affine filter law](properties/affine_filter.py) shares its stopping
checks with the [budget law](properties/filter_budget.py). It exercises
both invariant and changed predicates on common choice streams.
The [initial seven paths](properties/reports/affine-filter-before.json)
exposed missing C and Dart support. After those repairs the
[expanded run](properties/reports/affine-filter-expanded.json) and
[fresh run](properties/reports/affine-filter-expanded-fresh.json) at 3bf7cc5
exposed F273 in Ada and Pascal, plus unsupported requests in COBOL,
Fortran and Lira. Both seeds were rerun at 163d9b9. The comparison covers
bounded generation only. Rattle remains unmeasured here.

### Changing the formula on an integer recording

The [projection replay law](properties/README.md#replay-after-changing-a-formula)
uses hegeltest 0.6.1 with libhegel 0.53.8 to shrink ten failures per batch.
At 0289af5, [34 of 45 paths](properties/reports/projection-replay-before.json)
matched all eight subsets. Six workers lacked the filtered control, Lua
could only read the raw recordings and four workers exposed the rejected
event directly. See F274 in the [findings](docs/findings.json).

At afe10c3f, all 45 matched the [repeat](properties/reports/projection-replay.json)
and [fresh batch](properties/reports/projection-replay-fresh.json) at seeds
1473101 and 1473217. These cover 19 distinct trace digests and 111 distinct
program and recording pairs. The native check exercises a single replay
of a bounded scalar. Generation, shrinking and the four-attempt runner
are reference checks in this law. Rattle remains unmeasured here.
[Original bindings](baselines/README.md#replaying-the-original-formula)
compare the unchanged callbacks separately. Rankings are unchanged.

### Python multiple failures on supplied recordings

| Law | Native frontend | Original | Evidence |
| --- | --- | --- | --- |
| [python-stacked-replay](properties/README.md#stacked-python-replay) | Python adaptation, public run | Python 0.6.1 with core 0.53.8 | [24/61 before](properties/reports/stacked-replay-before.json), [61/61 repaired](properties/reports/stacked-replay.json), [61/61 fresh](properties/reports/stacked-replay-fresh.json) |

F278 isolates a redundant call to a user-supplied reproducer. Both current
batches include the same singleton regression. The 121 distinct comparisons
cover per-recording retries, filtering, exception grouping and annotation.
Other APIs, discovery during generation and database replay remain unscored
by this law. No ranked score changes.

### Python replay diagnostics and callback interruption

| Law | Native frontend | Original | Evidence |
| --- | --- | --- | --- |
| [python-replay-divergence](properties/README.md#python-replay-divergence) | Python adaptation, run and clone | Python 0.6.1 with core 0.53.8 | [36/122 before](properties/reports/replay-divergence-before.json), [122/122 repaired](properties/reports/replay-divergence.json), [122/122 fresh](properties/reports/replay-divergence-fresh.json) |

F279 covers missing divergence output and F280 covers a user exception
hidden by an early interruption. The current batches overlap on 12 inputs.
These 232 distinct sequential V1 requests do not score concurrent behavior,
other APIs or nondeterministic replay. The worker ranking is unchanged.

### Lua scalar reduction and narrow integer generation

At 4e4220a1 the [shared matrix](https://github.com/yrashk/aufheben/blob/9ec89000/properties/reports/matrix.json) measured
295 exact Lua matches out of 1,020, 725 errors and zero other differences.
The [previous row](https://github.com/yrashk/aufheben/blob/1eba3c0c/properties/reports/matrix.json)
had 181 matches and 839 errors. Fully matched families rose from 19 to 44.
Only the Lua row and revision changed. The Racket floor remains separate.

| Supplemental law | Paths | Evidence |
| --- | --- | --- |
| [Anchored histories](properties/README.md#filtered-distances-from-a-nonzero-endpoint) | C, Java, Lua, Python direct and frontend | [Before](properties/reports/anchored-history-before.json), [same inputs](properties/reports/anchored-history.json), [fresh](properties/reports/anchored-history-fresh.json). Each path matched 558 distinct requests across the two current runs. |
| Single integer envelopes | Lua | [76/90 before](properties/reports/lua-scalar-edges-before.json), [90/90 after](properties/reports/lua-scalar-edges.json) |
| Scalar tape variants | Lua | [484 failures, 484 repairs, 328 invalid inputs](properties/reports/lua-scalar-matrix.json) |

F281 through F283 cover the first unsupported searches, narrow tail
sampling and noncanonical recordings. Limits include compound reduction,
distances above 2⁶² − 1 and compressed compound output. Other workers
remain unmeasured on the new law. The pinned Python oracle supplies
expected behavior here. No original binding scores change.

### List schedules and counted sweeps

The [schedule law](properties/README.md#list-schedules) adds eight steps
to supplemental coverage. Under hegeltest 0.6.1 and libhegel 0.53.8,
both Python paths, Java and Lua matched all 96 requests in each of
[two](properties/reports/list-schedule.json) [batches](properties/reports/list-schedule-fresh.json)
with 184 distinct requests. C errored throughout. Other paths remain
untested on this law. The [matrix](properties/reports/matrix.json) rerun
matched 411 of 1,020 for Lua with 609 errors and 1,020 for Java.
See F284–F287 for the separate fixes.

Lua also matched the existing [432 fixed prefixes](properties/reports/lua-list-prefix.json),
[432 variable schedules](properties/reports/lua-variable-markers.json),
[21 marker controls](properties/reports/lua-list-markers.json) and
[90 scalar envelopes](properties/reports/lua-scalar-edges-list.json).
Run list_prefix.py, variable_markers.py, list_markers.py and
recording_widths.py (the last with --scalar-edges) from properties with
the same Lua argument and --out. The [fixed holdout](properties/reports/lua-list-prefix-fresh.json)
with --fresh and [variable holdout](properties/reports/lua-variable-markers-fresh.json)
with --seed 8423149 also matched 432 each. Compound encoding now covers short
blocks. The standalone checker skips 58 list shrink searches while
verifying their final recordings. No original comparisons changed.

### C list recordings and precision filters

The [matrix](properties/reports/matrix.json) now measures 240 exact
matches and 780 errors for C, 411 matches and 609 errors for Lua, each
out of 1,020 programs. The separate Racket floor is unchanged.
The pinned hegeltest 0.6.1 and libhegel 0.53.8 [supplemental campaigns](properties/README.md#list-exhaustion)
cover native C, Java, Lua and both Python paths. All five matched
33 distinct exhaustion requests and 24 precision requests per path.
Other paths remain unmeasured here. No original binding scores changed.

C matched all 96 requests in each [schedule](properties/reports/c-list-schedule.json)
[batch](properties/reports/c-list-schedule-fresh.json) after the
[intermediate raw writer](properties/reports/c-list-schedule-raw.json).
The standalone verifier compared 290 generation runs and 174 final
recordings with changed predicates. It skips 58 dependent runs and
does not score list shrink searches. C callers must rebuild for the
larger result buffer. See [C maintenance](implementations/c/MAINTENANCE.md).

| Retained C checks | Exact matches |
|---|---|
| Fixed prefixes | [432](properties/reports/c-list-prefix.json) and [432](properties/reports/c-list-prefix-fresh.json) |
| Variable markers | [432](properties/reports/c-variable-markers.json) and [432](properties/reports/c-variable-markers-fresh.json) |
| Marker controls | [21](properties/reports/c-list-markers.json) |
| Scalar recording widths | [90](properties/reports/c-recording-widths.json) |
| Filtered and affine integer searches | [108](properties/reports/c-filtered-history.json) and [85](properties/reports/c-affine-history.json) |

Run the same marker, prefix and scalar commands as for Lua, using
`--worker c ../implementations/c/build/worker`. The fresh differential
campaign at seed 1478251 matched 120 programs each for
[C](properties/reports/c-lists-1478251.json) and [Lua](properties/reports/lua-lists-1478251.json).
The [first C run](properties/reports/c-lists-1478251-before.json) retains
the reduced unsupported boundary. From properties, repeat with the
worker argument last, substituting `lua ../implementations/lua/worker.lua`
for the Lua run.

```sh
python differential.py --vary-budget --cases 24 --seed 1478251 \
  --family list --family list-precision --family list-saturation \
  --family list-boundaries --family fixed-vector-copies \
  --out /tmp/lists.json --worker ../implementations/c/build/worker
```

### Dependent intervals and changed predicates

The [new law](properties/README.md#dependent-interval-histories) checks
seven steps with hegeltest 0.6.1 and libhegel 0.53.8. Native C, Lua,
Java and both Python paths each matched 70 trials in each of
[two](properties/reports/dependent-history.json) [batches](properties/reports/dependent-history-fresh.json).
The batches share one history and cover 133 distinct worker inputs.
The separate [Python original comparison](baselines/README.md#dependent-intervals)
adds a stale-choice control. These measurements leave other paths
unscored on the new law.

The [ranked matrix](properties/reports/matrix.json) rerun matched 266 of
1,020 for C with 754 errors. Java and both Python paths retained 1,020
matches each. The standalone C verifier now checks all runs in fixtures.json
and extra.json, covering 348 successful generation runs and 174 final
failure replays. It does not verify those 174 shrink schedules.

The [supplemental recheck](properties/reports/dependent-history-recheck.json)
retains all executions, including reductions and repeated requests.
There are 471 distinct requests among 477 executions. C and Lua each
matched 278 with 199 errors outside their signed domains. Java and both
Python paths matched 477. No supplemental trials enter the ranking.

| Source | Executions | C and Lua matches per path |
|---|---:|---:|
| [Generated intervals](properties/reports/dependent-meetings.json) | 192 | 134 |
| [Whole-word intervals](properties/reports/whole-word-intervals.json) | 96 | 6 |
| [Prior seven-budget schedule](properties/reports/dependent-schedule.json) | 42 | 35 |
| [Fresh cases and reductions](properties/reports/c-dependent-1479251.json) | 147 | 103 |

From properties, reproduce the 144 fresh inputs and three reductions with
the following command. Then pass the four sources above in order to
report_matrix.py with the five worker arguments and --out from the law.

```sh
python differential.py --vary-budget --cases 24 --seed 1479251 \
  --family dependent --family dependent-edges --family dependent-span \
  --family dependent-compact --family dependent-pool --family dependent-unsigned \
  --out /tmp/c-dependent.json --worker ../implementations/c/build/worker
```

### Unsigned and translated intervals

[New subset definitions and controls](properties/README.md#unsigned-and-wide-intervals)
use hegeltest 0.6.1 and libhegel 0.53.8. Results below show exact executions
on the first seed and an independent rerun on the second seed. Keep these
separate from ranked families. Lua returned worker or replay errors for
all 284 new executions. C, Java and both native Python paths matched all
284. The C result structure has grown. Rebuild callers before testing.

| Racket CS 8.16 | Before | Same inputs | Fresh |
|---|---:|---:|---:|
| Dependent predicate | [20/70](properties/reports/racket-dependent-history-before.json) | [70/70](properties/reports/racket-dependent-history.json) | [70/70](properties/reports/racket-dependent-history-fresh.json) |
| Unsigned | [50/70](properties/reports/racket-unsigned-history-before.json) | [70/70](properties/reports/racket-unsigned-history.json) | [70/70](properties/reports/racket-unsigned-history-fresh.json) |
| Translated tails | [24/72](properties/reports/racket-wide-interval-history-before.json) | [72/72](properties/reports/racket-wide-interval-history.json) | [72/72](properties/reports/racket-wide-interval-history-fresh.json) |

The same four historical sources now match in [C](properties/reports/c-dependent-wide.json)
and [Racket](properties/reports/racket-dependent-wide.json) on all 477 executions.
The [rounding recheck](properties/reports/c-wide-rounding.json) includes the same
96 whole-word executions. Keep its 193 matches separate. On the 1,020-program
matrix C improved from 266 to 304 matches with 716 errors. Racket retained
1,020 matches. The standalone Racket suite shrank its false property to 10.

From properties, reproduce the [33-family floor](properties/reports/racket-floor-1480729.json)
from d85d2c7 (330 matches), the [forced-marker control](properties/reports/racket-control-1480799.json)
(four differences in eight trials), and the C [unsigned](properties/reports/c-unsigned-1480213.json)
and [wide](properties/reports/c-wide-1480559.json) runs (160/160 and 144/180).
The control and the last command should report differences. F297 retains
the unsupported two-value interval. C worker shrinking beyond 64-bit
coordinates remains unsupported.

```bash
args=()
for family in $(python -c 'from differential import FAMILIES; print(*FAMILIES[:33])'); do
  args+=(--family "$family")
done
python differential.py --vary-budget --cases 10 --seed 1480729 "${args[@]}" \
  --out /tmp/floor.json --worker racket ../implementations/racket/worker.rkt
python differential.py --control --vary-budget --cases 8 --seed 1480799 --family list \
  --out /tmp/control.json --worker racket ../implementations/racket/worker.rkt
python differential.py --vary-budget --cases 32 --seed 1480213 --family unsigned64 \
  --family dependent-unsigned --family dependent-span --family dependent-pool \
  --family unsigned-threshold --out /tmp/unsigned.json --worker ../implementations/c/build/worker
python differential.py --vary-budget --cases 36 --seed 1480559 --family signed-wide-tail \
  --family integer-seam --family integer-upper-seam --family signed-endpoints \
  --family signed-cardinality --out /tmp/wide.json --worker ../implementations/c/build/worker
```

### C and the signed cardinality boundary

[The dependent law](properties/README.md#signed-cardinality-across-a-dependent-interval)
covers both signs, changed predicates and exact recordings. C with GCC
14.2.0 now matches 144/144, as do Racket, Java and both native Python
paths. Lua has 48 generation errors and 96 replay errors. The [historical
recheck](properties/reports/c-cardinality-recheck.json) matches 454/454
including reductions (453 distinct requests). The [fresh varied-budget
campaign](properties/reports/c-cardinality-1481201.json) matches 160/160.
These supplemental checks do not enter the ranked matrix.

C moved from 304 to 316 matches among 1,020 matrix inputs. The gains
were four integer-i128-seam, six signed-cardinality and two bigint cases.
704 errors remain, including four bigint programs beyond signed 192 bits.
F297 retains the original failure. Compilers without 192-bit support
still reject that interval. Rebuild callers for the new result size.
The native worker still excludes failure searches beyond 64-bit coordinates.

From properties with hegeltest 0.6.1 and libhegel 0.53.8, run

```sh
python report_matrix.py reports/c-wide-1480559.json reports/signed-cardinality-before.json \
  reports/signed-cardinality-extra.json reports/v-cardinality.json \
  --worker c ../implementations/c/build/worker --out /tmp/cardinality-recheck.json
python differential.py --vary-budget --cases 80 --seed 1481201 \
  --family integer-i128-seam --family signed-cardinality \
  --out /tmp/cardinality.json --worker ../implementations/c/build/worker
```

### Large origins with small shrink distances

The [second anchored layout](properties/README.md#shrinking-from-a-large-origin)
moves the search to 17-byte and 24-byte integers. C (GCC 14.2.0) now
matches 384/384 executions across two seeds, as do Racket, Java and both
native Python paths. Lua returned errors on all 384. The original
seed 1476001 C anchored run matched 288/288 before and after this change.
The matrix now has 327 C matches and 693 errors out of 1,020. Six new
matches come from i128-failure, two from wide-offset-failure and three
from wide-residue. The worker now ranks distances for one-sided intervals
with span through UINT64_MAX within the compiler's supported domain.

The [fresh campaign](properties/reports/c-distance-1481599.json) matched
36/36, 17/36 and 29/36 respectively. Both minimized errors remain in F299.
The [recheck](properties/reports/c-distance-recheck.json) includes those
inputs, both reductions and two earlier campaigns. Of 368 executions
(366 distinct requests), 228 matched and 140 exceeded signed 192-bit
bounds. Keep these overlapping reports outside the ranking.

Run from properties with hegeltest 0.6.1 and libhegel 0.53.8. The first
command reports the outstanding unsupported cases.

```sh
python differential.py --vary-budget --cases 36 --seed 1481599 --family i128-failure \
  --family wide-offset-failure --family wide-residue --out /tmp/distance.json \
  --worker ../implementations/c/build/worker
python report_matrix.py reports/wide-offset-before.json reports/wide-residue-local.json \
  reports/c-distance-1481599.json --worker c ../implementations/c/build/worker --out /tmp/recheck.json
```

### Copied counts, delayed failures and Kotlin recording bytes

[Two supplemental laws](properties/README.md#copying-a-count) compare
Kotlin/JVM 2.1.21, Java on OpenJDK 21.0.13, Lua 5.4.7, Racket CS 8.16
and both native Python workers against hegeltest 0.6.1 and libhegel
0.53.8. The first covers 138 distinct requests in 144 executions per
path. The second covers 75 in 80. Keep both separate from ranked
families and overlapping historical reports.

| Path | Copy first seed before | Copy fresh before lifting limits | Copy after per seed | Late totals before | Late totals after per seed |
|---|---:|---:|---:|---:|---:|
| Kotlin | 33/72 | 72/72 | 72/72 | 40/40 | 40/40 |
| Java | 72/72 | 64/72 | 72/72 | 20/40 | 40/40 |
| Racket | 72/72 | 64/72 | 72/72 | 20/40 | 40/40 |
| Lua | 72/72 | 72/72 | 72/72 | 32/40 | 40/40 |
| Python native | 72/72 | 72/72 | 72/72 | 40/40 | 40/40 |
| Python frontend | 72/72 | 72/72 | 72/72 | 40/40 | 40/40 |

The fresh copy batch first ran after the Kotlin scheduler and writer
repairs. Java and Racket retained generation errors for maxima 11 and 12.
With shrinking off, both now accept maxima 0 through 65 and budgets
above 24. Lua confirms the first failing sum on four decoded recordings.
The same matrix now matches 202/1,020 in Kotlin (previously 184),
411/1,020 in Lua and 1,020/1,020 each in Java and Racket. The remaining
818 Kotlin and 609 Lua errors stay visible.

Kotlin's [historical comparison](properties/reports/kotlin-count-recheck-before.json)
improved from 187 to [365 matches in 372 executions](properties/reports/kotlin-count-recheck.json)
with 323 distinct inputs. Seven dependent bounds exceed Long. The
producer now decodes tagged unsigned seeds before invoking Hegel and
preserves the tags in worker requests. The [fresh comparison](properties/reports/kotlin-copy-1482231.json)
matched 192/192. Dependent histories moved from [50/70](properties/reports/kotlin-dependent-history-before.json)
to [70/70](properties/reports/kotlin-dependent-history.json) and [70/70](properties/reports/kotlin-dependent-history-fresh.json).
All 40 scalar compression probes [before](properties/reports/kotlin-compression-before.json)
and [after](properties/reports/kotlin-compression.json) were rejected at
integer parsing. They give no evidence about the compressor. Multivalue
recordings in the two new laws exercise that path. Lists still account
for 116 skipped standalone Kotlin programs.

From properties after [worker setup](implementations/kotlin/MAINTENANCE.md), run

```sh
python report_matrix.py reports/count-schedule.json reports/count-schedule-fresh.json \
  reports/total-schedule.json reports/total-schedule-fresh.json reports/dependent-schedule.json \
  reports/count-mutations.json --worker kotlin 'sh ../implementations/kotlin/worker.sh' --out /tmp/recheck.json
python differential.py --vary-budget --cases 32 --seed 1482231 --family dependent \
  --family counted-draws --family sized-draws --family tuple-copies --family affine-copies \
  --family product --out /tmp/copies.json --worker sh ../implementations/kotlin/worker.sh
python recording_widths.py --compression-edges --worker kotlin 'sh ../implementations/kotlin/worker.sh' \
  --out /tmp/compression.json
```

### Nested rows, forced stops and mixed branches

The [nested marker law](properties/README.md#nested-marker-alignment)
covers the interaction between a forced stop, sibling rows and the
following draw. With hegeltest 0.6.1 and libhegel 0.53.8, Kotlin went
from 0/60 to 60/60 and Racket from 50/60 to 60/60. Java, Lua and both
native Python paths matched both runs. All six matched the fresh 60.
Racket had rejected an integer in a forced Boolean slot. The [matrix](properties/reports/matrix.json)
retains Racket's 1,020 matches. Kotlin now matches 318 (previously 202)
with 702 errors. The following supplemental comparisons carry no points.

| Kotlin law | Earlier matches | Same inputs | Fresh | Fresh seed |
| --- | --- | --- | --- | --- |
| List schedule | [0/96](properties/reports/kotlin-list-schedule-before.json) | [96](properties/reports/kotlin-list-schedule.json) | [96](properties/reports/kotlin-list-schedule-fresh.json) | 1477119 |
| List exhaustion | [0/18](properties/reports/kotlin-list-exhaustion-before.json) | [18](properties/reports/kotlin-list-exhaustion.json) | [18](properties/reports/kotlin-list-exhaustion-fresh.json) | 1478149 |
| Precision filter | [0/12](properties/reports/kotlin-list-precision-filter-before.json) | [12](properties/reports/kotlin-list-precision-filter.json) | [12](properties/reports/kotlin-list-precision-filter-fresh.json) | 1478161 |
| Variable markers | [288 differences, 144 untested](properties/reports/kotlin-variable-markers-before.json) | [432](properties/reports/kotlin-variable-markers.json) | [432](properties/reports/kotlin-variable-markers-fresh.json) | 8423149 |

An [intermediate campaign](properties/reports/kotlin-nested-1483187-before.json)
exposed a copied integer in a Boolean slot. The reduction retains seed
2784038555190317249 and budget 64. Kotlin now repairs that generation
proposal and rejects the same type mismatch in strict replay. The
[rerun](properties/reports/kotlin-nested-1483187.json) and
[fresh comparison](properties/reports/kotlin-nested-1483319.json)
each matched 144/144. The five [historical reports](properties/reports/kotlin-nested-recheck.json)
overlap each other and the rerun. Kotlin and Racket matched 579 executions
each covering 458 distinct requests including reductions. The
[pre-list Kotlin worker](properties/reports/kotlin-nested-recheck-before.json)
errored throughout. The [Kotlin verifier](implementations/kotlin/MAINTENANCE.md#list-markers-and-nested-sequences)
still skips 58 list shrink schedules and requires Long elements.

Run from properties after worker setup. For the four table rows run
`list_schedule.py`, `list_exhaustion.py`, `list_precision_filter.py` and
`variable_markers.py` with `--worker kotlin 'sh ../implementations/kotlin/worker.sh' --out /tmp/result.json`,
then repeat with the listed `--seed`.

```sh
python report_matrix.py reports/kotlin-nested-1483187-before.json reports/java-nested-limits.json \
  reports/swift-nested-before.json reports/lua-lists-1478251.json reports/c-lists-1478251-before.json \
  --worker kotlin 'sh ../implementations/kotlin/worker.sh' \
  --worker racket 'racket ../implementations/racket/worker.rkt' --out /tmp/history.json
for seed in 1483187 1483319; do
  python differential.py --vary-budget --cases 24 --seed "$seed" --family list --family nested \
    --family nested-limits --family nested-alias-paths --family records --family list-precision \
    --out "/tmp/nested-$seed.json" --worker sh ../implementations/kotlin/worker.sh
done
```

### Signed ties and Kotlin scalar search

The [signed tie law](properties/README.md#signed-ties-after-filtering)
checks both signs of a filtered failure and moves the predicate across
zero. With hegeltest 0.6.1 and libhegel 0.53.8 all six native paths
matched 72/72 per seed. Kotlin previously matched only the 36 replays.
The [original Python comparison](properties/reports/signed-tie-public.json)
and [fresh comparison](properties/reports/signed-tie-public-fresh.json)
matched all 144 public callback histories against native Python. These
reuse worker inputs and carry no matrix points. Other original frontends
remain unmeasured on this law.

Kotlin/JVM 2.1.21 on JDK 21.0.13 now matches 411 of 1,020 [matrix
inputs](properties/reports/matrix.json), up from 318. There are 609
errors. [Standalone verification](implementations/kotlin/MAINTENANCE.md#single-integer-search)
covers 464 full traces and 174 final replays. The 58 skipped list searches
and the Long range limit remain open.

| Supplemental Kotlin law | Earlier | Same inputs | Fresh | Fresh seed |
| --- | --- | --- | --- | --- |
| Affine | [51/85](properties/reports/kotlin-affine-history-before.json) | [85](properties/reports/kotlin-affine-history.json) | [85](properties/reports/kotlin-affine-history-fresh.json) | 8423189 |
| Filtered | [72/108](properties/reports/kotlin-filtered-history-before.json) | [108](properties/reports/kotlin-filtered-history.json) | [108](properties/reports/kotlin-filtered-history-fresh.json) | 1473923 |
| Anchored | [192/288](properties/reports/kotlin-anchored-history-before.json) | [288](properties/reports/kotlin-anchored-history.json) | [288](properties/reports/kotlin-anchored-history-fresh.json) | 1476137 |

The [historical comparison](properties/reports/kotlin-scalar-recheck-before.json)
moved from 263 matches and 508 errors to [771 matches](properties/reports/kotlin-scalar-recheck.json)
on 771 distinct requests including three reductions. The [first](properties/reports/kotlin-scalar-1484197.json)
and [second](properties/reports/kotlin-scalar-1484279.json) varied-budget
campaigns each matched 200/200 across ten families. Run from properties
with the Kotlin worker built. For the table run `affine_history.py`,
`filtered_history.py` and `anchored_history.py` with
`--worker kotlin 'sh ../implementations/kotlin/worker.sh' --out /tmp/law.json`,
then repeat with each listed `--seed`.

```sh
python report_matrix.py reports/java-scalar.json reports/crossing-window-before.json \
  reports/negative-window-before.json reports/java-mapped-window.json \
  --worker kotlin 'sh ../implementations/kotlin/worker.sh' --out /tmp/scalar-recheck.json
for seed in 1484197 1484279; do
  python differential.py --vary-budget --cases 20 --seed "$seed" \
    --family crossing-window --family negative-window --family mapped-window \
    --family signed-endpoints --family int32-window --family divisible-window \
    --family threshold --family sparse-threshold --family offset-threshold \
    --family integer-tag-window --out "/tmp/scalar-$seed.json" --worker sh ../implementations/kotlin/worker.sh
done
```

### Kotlin list shrinking and interrupted callbacks

The [transfer and cap laws](properties/README.md#list-transfers-and-exhausted-shrink-prefixes)
compare hegeltest 0.6.1 with libhegel 0.53.8 against six native paths.
Java, Racket and both Python workers matched every step. At this
revision Lua reported errors on the searches and matched the explicit
replays. Kotlin matched all steps. See the [Lua reruns](#filtered-list-transfer)
for later results. These supplemental checks carry no ranking points.

| Law | Kotlin before | Same inputs | Fresh seed | Distinct requests over both seeds |
| --- | --- | --- | --- | --- |
| Transfer | [32/48](properties/reports/list-transfer-history-before.json) | [48/48](properties/reports/list-transfer-history.json) | [48/48](properties/reports/list-transfer-history-fresh.json) | 88 |
| Cap | [16/24](properties/reports/list-cap-history-before.json) | [24/24](properties/reports/list-cap-history.json) | [24/24](properties/reports/list-cap-history-fresh.json) | 41 |

On these same requests the unmodified original Python API and native
Python matched all public callback sequences and exception outcomes.
The [transfer](properties/reports/list-transfer-public.json) and
[fresh transfer](properties/reports/list-transfer-public-fresh.json)
batches each have 48 comparisons. The [cap](properties/reports/list-cap-public.json)
and [fresh cap](properties/reports/list-cap-public-fresh.json) batches each
have 22 after removing duplicate requests within a batch. Other original
frontends remain unmeasured on these laws.

Kotlin/JVM 2.1.21 on JDK 21.0.13 improved from 411 to 474 matches in
the [1,020-input matrix](properties/reports/matrix.json), leaving 546
errors. [Standalone checks](implementations/kotlin/MAINTENANCE.md#list-shrink-histories)
now cover all 522 fixture traces with 174 separate final replays. This
closes the 58 skipped list searches in that corpus. Signed elements,
nested lists and larger fixed vectors still need general shrink searches.

Six historical reports contain 653 executions over 573 distinct requests.
Kotlin went from [121 matches and 532 errors](properties/reports/kotlin-list-shrink-recheck-before.json)
through [516 matches and 137 differences](properties/reports/kotlin-list-shrink-recheck-intermediate.json)
to [653 matches](properties/reports/kotlin-list-shrink-recheck.json).
The intermediate reports describe the in-progress Kotlin edit based on
0ba90765 before the strict prefix guard. Its [campaign](properties/reports/kotlin-list-shrink-1485187-intermediate.json)
found 14 extra-choice differences in four families. The repaired worker
matched [all 192 inputs and four reductions](properties/reports/kotlin-list-shrink-reductions.json).
The [same seed](properties/reports/kotlin-list-shrink-1485187.json) and
[fresh campaign](properties/reports/kotlin-list-shrink-1485397.json)
each matched 192/192. The same-seed recheck overlaps the reductions report.

From properties with the Kotlin worker built, run

```sh
python report_matrix.py reports/list-minima-before.json reports/list-multiple-high-before.json \
  reports/pharo-list-before.json reports/pharo-list.json reports/sum-window.json reports/sum-continuation.json \
  --worker kotlin 'sh ../implementations/kotlin/worker.sh' --out /tmp/list-recheck.json
python report_matrix.py reports/kotlin-list-shrink-1485187-intermediate.json \
  --worker kotlin 'sh ../implementations/kotlin/worker.sh' --out /tmp/reductions.json
for seed in 1485187 1485397; do
  python differential.py --vary-budget --cases 16 --seed "$seed" \
    --family fixed-pair-window --family fixed-pair-sum --family fixed-pair-bytes \
    --family sum --family sum-span --family sum-min-two --family sum-required-four \
    --family sum-required-triples --family sum-continuation --family sum-window \
    --family sum-wide-pairs --family sum-triplets --out "/tmp/list-$seed.json" \
    --worker sh ../implementations/kotlin/worker.sh
done
```

### Filtered list transfer

The [filtered transfer law](properties/README.md#filtering-during-list-transfer)
checks that a window widened only over rejected sums preserves every
attempt. With hegeltest 0.6.1 and libhegel 0.53.8, Java and Lua each
[matched 16 of 32](properties/reports/filtered-transfer-history-before.json)
before the changes. Java's protocol adapter rejected the combination
of filter and threshold. Lua lacked list searches. All six native
paths matched [32/32](properties/reports/filtered-transfer-history.json)
and [32/32 fresh](properties/reports/filtered-transfer-history-fresh.json).
The batches cover 58 distinct requests. The original Python API and
native Python matched [32 public comparisons](properties/reports/list-filtered-public.json)
and [30 fresh](properties/reports/list-filtered-public-fresh.json) on the same
inputs. Other original bindings remain unmeasured for this law.

[Java](implementations/java/MAINTENANCE.md#filtered-list-search) retained
1,020 matches. [Lua](implementations/lua/MAINTENANCE.md#filtered-list-search)
moved from 411 to 474 of 1,020 [matrix inputs](properties/reports/matrix.json),
leaving 546 errors. Lua matched all 522 standalone traces and 174 final
replays. Its exact list search targets nonnegative zero-based integers
through 2⁶² − 1 in variable lists or a fixed pair. The following reruns
are supplemental and leave matrix scores unchanged.

| Lua law | Earlier | Same inputs | Fresh |
| --- | --- | --- | --- |
| Transfer | [32/48](properties/reports/list-transfer-history.json) | [48/48](properties/reports/lua-list-transfer-history.json) | [48/48](properties/reports/lua-list-transfer-history-fresh.json) |
| Cap | [16/24](properties/reports/list-cap-history.json) | [24/24](properties/reports/lua-list-cap-history.json) | [24/24](properties/reports/lua-list-cap-history-fresh.json) |

Reusing the [six historical reports](#kotlin-list-shrinking-and-interrupted-callbacks)
moved Lua from [121 matches and 532 errors](properties/reports/lua-list-shrink-recheck-before.json)
to [653 matches on 573 distinct requests](properties/reports/lua-list-shrink-recheck.json).
Lua also matched [192 inputs and four reductions](properties/reports/lua-list-shrink-reductions.json)
from Kotlin's earlier forced-stop discrepancy. The two varied-budget
campaigns matched [192/192](properties/reports/lua-list-shrink-1486187.json)
and [192/192](properties/reports/lua-list-shrink-1486397.json). Reuse
the Kotlin commands above with worker name `lua`, command
`lua ../implementations/lua/worker.lua` and campaign seeds 1486187 and
1486397. For differential.py pass the worker command as separate words.

### C integer pairs with filtered failure budgets

The [pair law](properties/README.md#filtered-pair-budgets-and-redistribution)
measures five subsets separately. C went from 20/50 (replays only)
to 50/50 on seed 1487001 and matched 50/50 on 1487129. Java, Kotlin,
Lua, Racket and both native Python paths also matched both batches.
The 100 executions include 93 distinct requests per path. These
supplemental observations add no ranking points. The matrix moved C
from 327 to 351 matches out of 1,020 by resolving six unsupported
cases in each of the four fixed-pair families. Other list lengths
and nonzero lower bounds remain unsupported for worker failure searches.

C also went from [26/65](properties/reports/c-pair-windows-before.json)
to [65/65](properties/reports/c-pair-windows.json) and
[65/65 fresh](properties/reports/c-pair-windows-fresh.json) on the
earlier window law. Six archived reports contain 844 distinct inputs
across 995 runs. All went from [unsupported](properties/reports/c-pair-recheck-before.json)
to [matched](properties/reports/c-pair-recheck.json). Fresh varied-budget
campaigns matched [128/128](properties/reports/c-fixed-pair-1487187.json)
and [128/128](properties/reports/c-fixed-pair-1487397.json). See
[C maintenance](implementations/c/MAINTENANCE.md#fixed-pair-search)
for compiler details and callback limitations. Run from properties/
with hegeltest 0.6.1 and libhegel 0.53.8.

```bash
worker=../implementations/c/build/worker
python report_matrix.py reports/{fixed-pair-before,fixed-pair,fixed-pair-fresh,fixed-pair-bytes,fixed-pair-wide,pharo-fixed-pairs}.json --worker c "$worker" --out archived.json
python pair_windows.py --worker c "$worker" --out windows.json
python pair_windows.py --seed 8423192 --worker c "$worker" --out windows-fresh.json
for seed in 1487187 1487397; do
  python differential.py --vary-budget --cases 32 --seed "$seed" \
    --family fixed-pair-window --family fixed-pair-sum --family fixed-pair-wide \
    --family fixed-pair-bytes --out "pairs-$seed.json" --worker "$worker"
done
```

### Health checks, exhaustion and filtered list windows

[Seven subsets](properties/README.md#health-checks-during-filtered-pair-searches)
compare complete traces under hegeltest 0.6.1 and libhegel 0.53.8.
C and Java each moved from [30/42](properties/reports/pair-health-history-before.json)
to [42/42](properties/reports/pair-health-history.json) and
[42/42 fresh](properties/reports/pair-health-history-fresh.json).
Kotlin, Lua, Racket and both Python workers matched both batches.
There are 77 distinct requests per path across 84 executions.
Original and native Python separately matched public calls and exceptions
on [seed 1488001](properties/reports/list-health-public.json) and
[seed 1488127](properties/reports/list-health-public-fresh.json).
The two workers now admit filtered failure windows between multiples
on signed lists. The [endpoint probes](properties/reports/pair-filter-edges.json)
retain 32 unsupported requests per path where a multiple is included.
These supplemental comparisons do not change ranked scores.

The four fixed-pair families also matched in both varied-budget batches
for [C first](properties/reports/c-health-pairs-1488187.json),
[C second](properties/reports/c-health-pairs-1488397.json),
[Java first](properties/reports/java-health-pairs-1488187.json) and
[Java second](properties/reports/java-health-pairs-1488397.json).
Repeat the preceding differential.py loop with seeds 1488187 and
1488397 and 16 cases per family. Use separate output files for
`--worker ../implementations/c/build/worker` and
`--worker sh ../implementations/java/worker.sh`.

### Signed singleton lists and replay across shapes

The [wrapper law](properties/README.md#signed-singleton-lists-and-scalar-replay)
supplements the ranked integer and list families. Both Python paths,
Racket, C, Java, Kotlin and Lua matched [50/50](properties/reports/singleton-history.json)
and [50/50 fresh](properties/reports/singleton-history-fresh.json) on
the endpoint histories, covering 90 distinct requests per path.
[Previously](properties/reports/singleton-history-before.json) the
Python program worker inserted flags, Racket omitted reduction and
the C, Java and Kotlin adapters declined all ten singleton searches.
Lua and the Python frontend already matched. Public Python calls agree
on the [same seed](properties/reports/list-singleton-public.json) and
[fresh seed](properties/reports/list-singleton-public-fresh.json).

Results that stop short of the nearest failing multiple have their
own [baseline](properties/reports/singleton-stalled-before.json),
[18/18 rerun](properties/reports/singleton-stalled.json) and
[24/24 fresh](properties/reports/singleton-stalled-fresh.json).
These 42 distinct requests include explicit replay of a smaller
failure. The [original and native Python comparison](properties/reports/list-stalled-public.json)
and [second batch](properties/reports/list-stalled-public-fresh.json)
measure callbacks and exception outcomes separately.

Across the [first](properties/reports/singleton-sweep-1489187.json) and
[second](properties/reports/singleton-sweep-1489397.json) varied-budget
campaigns all seven workers matched [128/128](properties/reports/singleton-sweep.json).
The [old Python reduction](properties/reports/singleton-crossing-before.json)
preserves a choice mismatch on [−2,0] with seed 3176700307627326072
and budget eight. The [recheck](properties/reports/singleton-recheck.json)
includes that reduction and the original 16 inputs, which overlap the
first campaign. No supplemental result increases the ranking. All
seven matrix scores stayed unchanged. General signed lists of length
greater than one remain open.

### Signed pair transfers across zero

With hegeltest 0.6.1 and libhegel 0.53.8, the [six named checks](properties/README.md#signed-pairs-and-filtered-windows)
exercise a negative transfer and a positive transfer stopped by the upper
bound. Seed 0 and budget 7 give [−3, −3] then [0, −6] with recording
`AXicY2IAAi5GBjj1CwAB/wET`. Budget 8 targets [7, 7] then [5, 9].

| Native path | [Before](properties/reports/signed-pair-history-before.json) | [Same inputs](properties/reports/signed-pair-history.json) | [Fresh](properties/reports/signed-pair-history-fresh.json) |
| --- | ---: | ---: | ---: |
| Python direct | 33/60 | 60/60 | 60/60 |
| Python adapted, Racket, Kotlin each | 30/60 | 60/60 | 60/60 |
| Java | 20/60 | 60/60 | 60/60 |
| Lua | 30/60 | 30/60 | 30/60 |
| C | 20/60 | 20/60 | 20/60 |

C returned worker errors on every search, Lua on all except short.
Both handled replay and repair. The [original Python comparison](properties/reports/list-signed-public.json)
and [fresh comparison](properties/reports/list-signed-public-fresh.json)
matched all public callbacks and outcomes. Repeated boundary rows give
108 distinct requests across 120 executions. These results are supplemental.
Both Python paths share the native search. Across those paths, Racket, Java
and Kotlin, rerunning both prior pair-filter batches retained the same
input digests and all 100 matches per path.

In the [intermediate Racket run](properties/reports/signed-pair-intermediate.json)
two filtered cases skipped a zero probe. Python reproduced the same
reduced case, seed 5868043997076835003 with budget 8. Reduction reached
a time limit in Python, so minimality is unknown. The [recheck](properties/reports/signed-pair-recheck.json)
matched all five repaired paths on 96 generated programs across seeds
[1490187](properties/reports/signed-pair-sweep-1490187.json) and
[1490397](properties/reports/signed-pair-sweep-1490397.json), plus the
reduction. Its 145 comparisons per path include 48 repeated inputs.
Variable lengths and arbitrary predicates remain open.

### Removing a signed sum filter

Lua 5.4.7 now matches all 60 signed-pair checks on both the
[original](properties/reports/lua-signed-pair-history.json) and
[fresh](properties/reports/lua-signed-pair-history-fresh.json) inputs.
Its ranked score remains 474/1020. For the new
[filter removal law](properties/README.md#filter-removal-on-signed-pairs),
compare [before](properties/reports/signed-pair-relax-before.json),
[after](properties/reports/signed-pair-relax.json) and
[fresh](properties/reports/signed-pair-relax-fresh.json). Each batch
contains 40 executions, with 72 distinct requests across the two.
Lua advanced from 20 to 40. C matched 20 and returned errors on search
and rejection observation. Java, Kotlin, Racket and both Python workers
matched 30 each and returned errors on rejection observation. The
[original and native Python public calls](properties/reports/list-relax-public.json)
matched all 40 on both seeds, including the [second batch](properties/reports/list-relax-public-fresh.json).
Both rejection and a repaired predicate produce nonreproduction there.

The [inspection replay](properties/reports/signed-pair-inspection.json)
combines the previous signed sweep with [32 cases per family](properties/reports/lua-signed-1491187.json)
and a [second seed](properties/reports/lua-signed-1491397.json). Across
274 comparisons per path there are 226 distinct requests. Lua matched
274. Java, Kotlin, Racket and both Python workers matched 272 each.
The first divergence and its reduction exercise distinct causes
([F313](docs/findings.json)). C matched 12 and returned 262 errors.
These comparisons remain outside the ranked matrix.

A [single-pass experiment](properties/reports/lua-signed-single-pass.json)
ran individual inspection before bisection had stabilized. It reduced
the choice difference to seed 5868043997076835850, budget one. Repeating
bisection until stable restored the missing probes. The
[separate replay](properties/reports/signed-pair-single-pass-recheck.json)
covers the same 64 inputs plus this distinct reduction. Lua matched 65,
C matched three and the other five paths matched 63 each. Only the
reduction adds a request to the preceding evidence.

### Signed pair inspection and sign changes

[F313](docs/findings.json) led to a separate [pass-order law](properties/README.md#signed-pair-pass-order).
The [first batch](properties/reports/signed-pair-passes-before.json)
matched 17/24 for Java, Kotlin, Racket and both Python paths. After the
repair, these five paths and Lua matched 24/24 on [the same inputs](properties/reports/signed-pair-passes.json)
and [a fresh batch](properties/reports/signed-pair-passes-fresh.json).
C matched the 12 replay checks in each batch and returned errors on 12
searches. The 48 executions cover 34 distinct requests. Public native
Python callbacks against original Python improved from 17/24
([first](properties/reports/list-passes-public-before.json), [fresh](properties/reports/list-passes-public-before-fresh.json))
to 24/24 ([first](properties/reports/list-passes-public.json),
[fresh](properties/reports/list-passes-public-fresh.json)). The two
native Python paths share one engine.

The [combined replay](properties/reports/signed-pair-pass-recheck.json)
covers 355 distinct requests over 467 comparisons per path, including
128 fresh varied-budget programs ([first](properties/reports/pass-sweep-1492187.json),
[second](properties/reports/pass-sweep-1492397.json)). All six paths
matched 467. C matched 21 with 446 worker errors. The earlier signed
pair and filter removal laws retain their own results and denominators.
With explicit rejection observation, the six paths matched 40/40 on
[both](properties/reports/signed-pair-relax-observed.json)
[batches](properties/reports/signed-pair-relax-observed-fresh.json).
C remains at 20/40. A missing flag, a false flag and an empty blob each
produced errors on the rejection witness across all six paths.
These experiments are supplemental. The 170-family ranking is unchanged.

### Signed cancellation above binary64 precision

At seed 20, draw twice from −2⁵⁹ through 2⁵⁸+1 and fail at 1−2⁵⁸.
The sixth pair is [288230376151711745, −576460752303423488].
The fourth valid draw with a divisibility-by-three filter reaches the
same pair. Both searches take 179 callbacks and record
`AXicY2IAAi5GBjDFASQgTIY/AAMMAR0=` for [0, −288230376151711743].
That recording passes when the target is rounded to −2⁵⁸.

The [precision law](properties/README.md#signed-pair-precision) uses
hegeltest 0.6.1 and libhegel 0.53.8. C matched [18/36 before](properties/reports/signed-pair-precision-before.json).
All seven workers matched 36/36 on the [same inputs](properties/reports/signed-pair-precision.json)
and [fresh batch](properties/reports/signed-pair-precision-fresh.json).
There are 66 distinct requests across 72 executions. Native and original
Python public calls matched on [both batches](properties/reports/list-precision-public.json)
including the [second seed](properties/reports/list-precision-public-fresh.json).
[F314](docs/findings.json) records how an intentionally rounded transfer
changed the searches.

| C rerun | Same inputs | Fresh seed |
| --- | ---: | ---: |
| Signed transfers | [60/60](properties/reports/c-signed-pair-history.json) | [60/60](properties/reports/c-signed-pair-history-fresh.json) |
| Filter removal | [40/40](properties/reports/c-signed-pair-relax.json) | [40/40](properties/reports/c-signed-pair-relax-fresh.json) |
| Pass order | [24/24](properties/reports/c-signed-pair-passes.json) | [24/24](properties/reports/c-signed-pair-passes-fresh.json) |

The [expanded replay](properties/reports/signed-pair-precision-recheck.json)
retains all 467 earlier comparisons and adds two varied-budget batches
of 80 programs ([first](properties/reports/c-pair-sweep-1493187.json),
[second](properties/reports/c-pair-sweep-1493397.json)). All seven paths
matched 627 comparisons covering 515 distinct requests. C remains at
351/1020 on the separate ranked matrix. This evidence covers fixed pairs
with common bounds spanning zero. Variable signed lengths remain open.

## COBOL signed scalar search and projected parity

At 1a91eb92 the [ranked sample](properties/reports/matrix.json) rises
from 177 to 274 exact programs across 1,020 requests. Of 170 families,
42 match all six examples. The other 746 requests returned errors.
There are no observed trace disagreements in this sample. GnuCOBOL
3.2.0 shares a signed 16-bit search between the public paragraph API
and the JSON-lines worker. The [maintenance notes](implementations/cobol/MAINTENANCE.md#signed-scalar-checks)
cover the manual defects, recording replay and arithmetic limits.

The [precision law](properties/README.md#filter-parity-beyond-binary64-precision)
compares positive and negative changes of scale above 2⁵⁵. At seeds
1494001 and 1494127, C, COBOL, Java, Kotlin, Lua, Racket and both Python
paths each matched 240 distinct requests against hegeltest 0.6.1 with
libhegel 0.53.8. The original Python public calls use those same inputs.
F315 separates the rejection replay from the repaired predicate.
The following counts are supplementary. Repeated witnesses between
batches and public comparisons earn no additional ranking credit.

| COBOL history | Before | Same seed | Fresh | Seeds |
| --- | --- | --- | --- | --- |
| Precision | [48/120](properties/reports/filtered-precision-history-before.json) | [120](properties/reports/filtered-precision-history.json) | [120](properties/reports/filtered-precision-history-fresh.json) | 1494001, 1494127 |
| Affine | [34/85](properties/reports/cobol-affine-history-before.json) | [85](properties/reports/cobol-affine-history.json) | [85](properties/reports/cobol-affine-history-fresh.json) | 8423181, 8423189 |
| Filtered | [48/108](properties/reports/cobol-filtered-history-before.json) | [108](properties/reports/cobol-filtered-history.json) | [108](properties/reports/cobol-filtered-history-fresh.json) | 1473801, 1473923 |
| Signed tie | [36/72](properties/reports/cobol-signed-tie-history-before.json) | [72](properties/reports/cobol-signed-tie-history.json) | [72](properties/reports/cobol-signed-tie-history-fresh.json) | 1484001, 1484153 |
| Anchored | [128/288](properties/reports/cobol-anchored-history-before.json) | [160](properties/reports/cobol-anchored-history.json) | [160](properties/reports/cobol-anchored-history-fresh.json) | 1476001, 1476137 |

In each anchored batch 64 shifted searches exceeded the source range
and 64 replays at 2⁶⁰ exceeded decimal operand limits. The worker
matched the 2⁵³ replays. The [first](properties/reports/cobol-scalar-1494187.json)
and [second](properties/reports/cobol-scalar-1494397.json) varied-budget
campaigns matched 120/120 and 144/144 respectively. From properties run

```sh
for law in affine_history filtered_history signed_tie_history anchored_history filtered_precision_history; do
  python "$law.py" --worker cobol ../implementations/cobol/build/worker --out "/tmp/$law.json"
done
for seed in 1494187 1494397; do
  set -- --family exhausted
  if [ "$seed" = 1494397 ]; then set -- --family sparse-threshold --family offset-threshold; fi
  python differential.py --seed "$seed" --vary-budget --cases 24 \
    --family crossing-window --family divisible-window --family negative-window \
    --family mapped-window "$@" --out "/tmp/cobol-$seed.json" --worker ../implementations/cobol/build/worker
done
```

The [historical scalar recheck](properties/reports/cobol-scalar-recheck.json)
compares the d549181d binary (`previous`) and 1a91eb92 (`cobol`) on
771 distinct requests including three prior reductions. Matches rose
from 64 to 769 with zero trace differences and two unsupported inputs.
Both use 0 through 65535 with budget 31. Seed 11517001229338985366
fails at 238 and seed 6929742844370566168 at 65535. To rerun with a
saved earlier executable from the same compiler use

```sh
python report_matrix.py reports/java-scalar.json reports/crossing-window-before.json \
  reports/negative-window-before.json reports/java-mapped-window.json \
  --worker cobol ../implementations/cobol/build/worker --worker previous /tmp/previous \
  --out /tmp/cobol-recheck.json
```

## COBOL unsigned 16-bit endpoints and tuple storage

At c8ca3a57 the [historical scalar recheck](properties/reports/cobol-diffuse-recheck.json)
matches all 771 inputs from the previous section. The remaining two
cases used 0 through 65535. Seed 11517001229338985366 shrinks to 238,
while seed 6929742844370566168 returns without reaching 65535 within
31 valid cases. Reuse the preceding report_matrix.py command with only
the current worker. The [ranked sample](properties/reports/matrix.json)
moves from 274 to 277 exact matches with 43 complete families,
743 errors and no trace differences. Generation still excludes values
below −32768 and above 65535.

The [diffuse laws and controls](properties/README.md#first-diffuse-integer-and-following-tuple-draw)
use hegeltest 0.6.1 and libhegel 0.53.8. All eight workers matched
220 distinct scalar requests each. The Python public comparison uses
the same requests. The tuple checks covered 38 distinct programs
because both seeds retain the same two regression steps. Seven paths
matched every step. C returned errors on both tuple subsets. F316
records the independent storage and stream failures. None of these
supplementary scores change the ranking.

The [first campaign](properties/reports/cobol-diffuse-1495187.json)
matched 72/72 and the [fresh campaign](properties/reports/cobol-diffuse-1495397.json)
matched 96/96. From properties run

```sh
for seed in 1495187 1495397; do
  set --
  if [ "$seed" = 1495397 ]; then set -- --family crossing-window; fi
  python differential.py --seed "$seed" --cases 24 --vary-budget \
    --family unsigned-threshold --family divisible-window --family mapped-window "$@" \
    --out "/tmp/cobol-diffuse-$seed.json" --worker ../implementations/cobol/build/worker
done
```

## C and Kotlin fixed product transfers

At 486c49c5, the [ranked sample](properties/reports/matrix.json)
adds 13 exact matches for C, bringing it to 364/1020 with 59 complete
families. Kotlin retains 474/1020 with 74 complete families. C returned
656 errors and Kotlin 546. Neither returned a different trace in
this ranked sample. The C worker now supports fixed product generation
with integer, affine and Boolean leaves. Variable shapes, failure
windows on tuples and tuple replay are still unsupported in C.

The [transfer law](properties/README.md#whole-block-transfers-with-forced-flags)
matched 80 distinct requests on each of eight native paths.
The original and native Python public comparisons reuse those inputs.
See F317 for the Kotlin repair. The [C tuple rerun](properties/reports/c-diffuse-tuple.json)
and [fresh batch](properties/reports/c-diffuse-tuple-fresh.json) also
matched all 38 distinct requests from the earlier law.
The [historical comparison](properties/reports/product-copy-recheck.json)
retains 514 distinct programs including reductions across 16 reports.
Both C and Kotlin matched all 514. These checks carry no ranking credit.

Fresh varied-budget campaigns against hegeltest 0.6.1 and libhegel 0.53.8
matched 64/64 each on seed 1496187 ([C](properties/reports/c-copy-1496187.json),
[Kotlin](properties/reports/kotlin-copy-1496187.json)) and seed 1496397
([C](properties/reports/c-copy-1496397.json), [Kotlin](properties/reports/kotlin-copy-1496397.json)).
From properties in Bash, with GSON_JAR set, run

```sh
python report_matrix.py reports/tuple-copies-before.json \
  reports/mixed-block-{nested,negative,positive,reversed}.json \
  reports/boolean-block-{flat,grouped,nested}.json \
  reports/mapped-{first,fresh}-{bare,identity,mapped,constant}.json \
  --worker c ../implementations/c/build/worker --worker kotlin 'sh ../implementations/kotlin/worker.sh' \
  --out /tmp/products.json
for seed in 1496187 1496397; do
  for name in c kotlin; do
    set -- ../implementations/c/build/worker
    if [ "$name" = kotlin ]; then set -- sh ../implementations/kotlin/worker.sh; fi
    python differential.py --seed "$seed" --vary-budget --cases 32 --family tuple-copies \
      --family affine-copies --out "/tmp/$name-copy-$seed.json" --worker "$@"
  done
done
```

### Replaying forced flags after a transfer

[Forced product](properties/README.md#forced-positions-in-transferred-products)
covers 160 distinct requests across seeds 1497001 and 1497133 with
hegeltest 0.6.1 and libhegel 0.53.8. At 8b6dc19a six paths matched only
the untouched tapes. C and COBOL returned errors throughout. After
d2ee9594 and 2b85492c C, Java, Kotlin, Lua, Racket and both Python workers
matched all eight subsets on [both](properties/reports/forced-product.json)
[seeds](properties/reports/forced-product-fresh.json). COBOL returned
160 replay errors. See F318 and the [mutation report](properties/reports/forced-product-control.json).
The same seven paths matched all 232 [historical steps](properties/reports/forced-product-mapped.json)
each. COBOL matched none. The 1,020-program matrix rerun preserved all
seven paths' existing counts, including Racket's 1,020 matches.

The isolated original Python binding and native adaptation agreed on all
[80 public calls](properties/reports/forced-product-public.json) and
[80 fresh requests](properties/reports/forced-product-public-fresh.json).
A reproduced failure took one callback. A passing predicate took four
before the replay miss. This measures the same inputs separately from
worker encoding. No ranking totals change. Other original bindings,
general mixed-type ordering and arbitrary edit schedules remain open.

All eight workers matched the [separate generation rerun](properties/reports/forced-side.json)
on 128 distinct requests with budgets 1 through 64. Generate the
[first](properties/reports/forced-1497187.json) and
[second](properties/reports/forced-1497397.json) inputs from properties
with the Python worker. Supply additional worker pairs to report_matrix.py
as in the previous section.

```sh
for seed in 1497187 1497397; do
  python differential.py --seed "$seed" --cases 32 --vary-budget \
    --family tuple-copies --family affine-copies --out "/tmp/forced-$seed.json" \
    --worker python -S ../implementations/python/worker.py
done
python report_matrix.py /tmp/forced-1497187.json /tmp/forced-1497397.json \
  --worker cobol ../implementations/cobol/build/worker --out /tmp/side.json
```

### Runs of forced flags and the COBOL tuple repair

[Adjacent flags](properties/README.md#adjacent-forced-flags-across-ordinary-choices)
exercises 120 distinct requests at seeds 1498001 and 1498133 with
hegeltest 0.6.1 over libhegel 0.53.8. At b4c1d282 COBOL returned errors on
all 60 first-seed requests. At a3dfadba all eight workers matched both
batches in all five subsets, including exact canonical output. F319
records a mutation that survived the initial four subsets. Original
and native Python matched on the same 120 public requests. Keep those
callback comparisons separate from worker scores.

The [COBOL replay rerun](properties/reports/cobol-forced-product.json)
and [fresh run](properties/reports/cobol-forced-product-fresh.json)
replace the earlier 160 errors in the displayed table. The historical
reports retain the original results. COBOL also matched all 232
[mapped replay steps](properties/reports/cobol-forced-product-mapped.json),
all 128 [generation regressions](properties/reports/cobol-flag-side.json)
and 64 [fresh generation programs](properties/reports/cobol-flag-1498277.json).
The matrix remains at 277 matches out of 1,020 for COBOL. The product
worker accepts integer, affine and Boolean fields. General tuple
shrinking, text and float fields remain open. No ranking points were added.

From properties after `make -B test` in implementations/cobol run

```sh
python forced_product.py --seed 1497133 --worker cobol ../implementations/cobol/build/worker --out /tmp/cobol-product.json
python mapped_replay.py --worker cobol ../implementations/cobol/build/worker --out /tmp/cobol-mapped.json
python differential.py --seed 1498277 --cases 32 --vary-budget --family tuple-copies --family affine-copies --out /tmp/cobol-fresh.json --worker ../implementations/cobol/build/worker
```

[Edited recordings](properties/README.md#missing-or-mistyped-ordinary-slots)
add 96 distinct failures on these two seeds. Each of eight paths first
matched the complete controls and refused every edited recording.
[COBOL CI](.github/workflows/cobol.yml) builds the worker, runs the native
suite and compares both replay laws, the mapped histories, F319 and all
four edit categories against the reports.

### Wide mapped values inside flag runs

[Wide flag runs](properties/README.md#wide-affine-tuples-with-forced-runs)
cover 120 distinct requests at seeds 1499001 and 1499133. Eight native
paths matched every callback, choice and reconstructed recording against
hegeltest 0.6.1 and libhegel 0.53.8. C matched 100 and returned 20 errors.
COBOL matched 16 and returned 104 errors. The [earlier per-input record](properties/reports/wide-flag-positions-before.json)
retains every error index by seed and subset. The live checks compare
positions as well as totals. F320 distinguishes incorrect arithmetic
from an ignored tuple window. The isolated Python original and native
frontend matched on the same public calls, measured separately.

Go 1.26.12 and TypeScript on Node 24.22.3 also joined the earlier replay
comparisons. Their [forced product](properties/reports/go-ts-forced-product-before.json)
and [adjacent flag](properties/reports/go-ts-flag-runs-before.json) reports
retain pre-repair errors. The [mapped histories](properties/reports/go-ts-mapped-replay-before.json)
lost 58 of 232 verdicts per path on raised and lowered windows.
After 3b0e18ca both paths matched all 232 [historical steps](properties/reports/go-ts-mapped-replay.json),
160 forced product and 120 adjacent flag requests. Each refused all
96 invalid edits after the complete controls passed. The displayed tables
include the additional paths without duplicating any earlier path.

The [generation comparison](properties/reports/wide-flag-side.json)
covers 223 distinct inputs in 224 rows on Go, TypeScript and Kotlin.
The [Lua comparison](properties/reports/lua-wide-pools.json) includes
those rows and the signed landmark histories. F321 records the one-draw
reduction and repair. The matrix reruns preserved Go and TypeScript at
1,020 matches and Kotlin and Lua at 474. Other original bindings,
arbitrary raw choice widths and general tuple shrinking remain separate work.

From properties with the workers built run

```sh
python check_wide_flags.py --worker go /tmp/go-worker --worker typescript 'node ../implementations/typescript/dist/worker.js'
python differential.py --seed 1499351 --vary-budget --cases 32 --family affine-copies --family tuple-copies --family shifted-divisible --out /tmp/generation.json --worker /tmp/go-worker
python differential.py --seed 1499521 --vary-budget --cases 48 --family int32-window --family integer-byte-window --out /tmp/pool.json --worker lua ../implementations/lua/worker.lua
python report_matrix.py reports/{wide-flag-generation,forced-1497187,forced-1497397,lua-pool-minimum,landmark-pools,v-landmarks-before,v-landmarks-fresh}.json --worker lua 'lua ../implementations/lua/worker.lua' --out /tmp/lua-recheck.json
```

### Signed cancellation and tag boundaries

[Projection edges](properties/README.md#signed-cancellation-in-forced-runs)
adds six replay subsets and a generation check. Both C and COBOL now
accept signed decimal coefficients through 512 digits in tuple maps.
F322 preserves the earlier errors. The [wide replay rerun](properties/reports/wide-flag-positions.json)
has no misses across ten paths and 120 requests per path. The same
workers matched another 144 distinct edge requests and 24 generation
programs. Public replay is scored separately for the Python original
and native frontend. No other original was measured by this law.

The [separate generation comparison](properties/reports/projection-side.json)
includes 320 rows and 319 distinct inputs. C matched all 319. COBOL
matched 261 and rejected 58 distinct scalar windows extending outside
−32768 through 65535. Repeating the main matrix at ff3a1e96 left C at
364 and COBOL at 277 matches out of 1,020. These results leave wide
raw sampling, general tuple shrinking and the remaining paths open.

Both repaired workers also matched each earlier flag-runs and
forced-product input on both seeds, refused the 96 edited ordinary
slots after passing their controls and matched 232 mapped replay
steps each. These reruns overlap previously published histories.
They add no new matrix points.

### Shifted scalar intervals and signed conversion

[Shifted filters](properties/README.md#shifted-filtered-intervals) add 216
distinct requests across seeds 1501001 and 1501187. All ten participating
native paths agreed on complete traces and recordings. The isolated
original and native Python callbacks agreed on the same inputs. No
other original is scored here. The public comparison driver now treats
an absent divisor or predicate as optional. Previously the driver could
mistake a missing key for a property failure.

COBOL accepts a single signed 64-bit interval with at most 98,304 values.
The [side comparison](properties/reports/shifted-generation-side.json)
matched all 499 distinct inputs including all 58 formerly unsupported
windows. F323 exposed a separate verdict error at −2³¹. Both builds
saw the same 96 programs. The [positions](properties/reports/signed-conversion-positions.json)
preserve all 17 discrepancies and the rerun. The [strict replay pass](properties/reports/shifted-generation-replay.json)
used 133 failures plus their repairs and skipped 155 nonfailures. These
overlap the generation reports. The [older sample](properties/reports/shifted-generation-history.json)
matched 627 of 629 distinct inputs. F324 retains the two other choices.

The [matrix](properties/reports/matrix.json) changed from 277 to 320
matches in COBOL with 53 complete families, 700 errors and zero
observed trace differences on those 1,020 requests. The gain is 43
previous errors in ten families. Kotlin retained 474 matches. Racket's
published sample is unchanged. No supplemental score changes a matrix cell.

### Sampling near the uniform fallback

[Signed tails](properties/README.md#signed-distribution-windows) compare
1,024 and 65,536 values near ±2^47. COBOL matched 55 of 92 distinct
requests. In the wider exponent sweep COBOL matched 322 of 502.
Nine other native paths matched both sets after the Kotlin repair.
[Both Kotlin builds](properties/reports/kotlin-tail-history.json)
matched 1,128 distinct historical inputs. The old worker missed one
signed tail and 18 sweep inputs. These are finite generation checks.
Other inverse rounding cases and wider scalar and tuple bounds
remain open.

### Rounding and the last uniform interval

[cdf-window and cdf-boundary](properties/README.md#signed-sampling-cutoff)
add 224 distinct generated requests and six one-draw checks around the
10⁻¹³ threshold. The earlier COBOL worker matched 70 of the first 112
and four of six at the reduced boundary. All ten workers matched both
seeds and the boundary after 1676f8e4. Python public calls compare
callbacks and exceptions separately on the same 224 requests.

The COBOL [paired](properties/reports/cobol-shifted-tail.json) and
[fresh paired](properties/reports/cobol-shifted-tail-fresh.json) runs
now match 92 of 92 distinct programs. The [first](properties/reports/cobol-tail-sweep-1501777.json)
and [second](properties/reports/cobol-tail-sweep-1501973.json) exponent
sweeps match 502 of 502. The previous discrepancy lists remain in F324.
[Fresh shifted generation](properties/reports/cdf-fresh.json) at seed
1502417 matched two batches of 48. [Strict replay](properties/reports/cdf-replay.json)
matched 89 recordings with both predicates and skipped seven nonfailures.
The ranked COBOL sample still has 320 matches and 700 errors.

The [COBOL archive](properties/reports/cobol-cdf-history.json) matched
1,143 rows across ten earlier reports, including the two historical
F324 windows. These represent 1,128 distinct requests. Both C++ paths
also matched the 224 cutoff requests and six boundary checks above.
Their independent public interfaces share a single C++ engine.

### Fortran integer failure windows

[joint-filter and joint-boundary](properties/README.md#intersecting-integer-filters)
exercise two assumptions, affine maps, shorter budgets, shrinking,
health checks, exhaustion and replay. F326 isolates a wrong generation
verdict independently of the 60 unsupported failure requests. Fortran
now matches 393 of 1,020 requests across the [ranked matrix](properties/reports/matrix.json),
up from 267. Complete families rose from 44 to 65. There are 627 errors
and zero other observed differences. The [scalar reducer](implementations/fortran/scalar.f90)
is specific to the worker. Public callbacks retain their own search.

The [historical comparison](properties/reports/fortran-scalar-history.json)
matched 739 rows with 725 distinct inputs previously refused. The
[fresh run](properties/reports/fortran-scalar-fresh.json) matched four
batches of 32. [Strict replay](properties/reports/fortran-scalar-replay.json)
matched 94 failures and their repairs, skipping 34 nonfailures. Both
published seeds also matched on affine-history, filtered-history,
shifted-filter and cdf-window. See the individual Fortran reruns in
[the report directory](properties/reports/). These checks overlap other
campaigns and do not add to the ranked score.

### Pascal reduction and C++ projection widths

[Shifted residues](properties/README.md#shifted-residues-and-wide-projections)
exercise assumptions that only hold after mapping. F327 reduces the
signed wire transition to one raw choice. The two C++ interfaces share
one native engine. Both retain 1,020 matches in the [matrix](properties/reports/matrix.json).
Free Pascal rose from 267 to 395 with 65 complete families, 625
errors and zero other observed differences. It gained 21 full families
and one request each in wide-offset-failure and wide-residue.

All three paths matched [852 distinct archived requests](properties/reports/residue-history.json)
across 867 rows. The earlier Pascal worker refused all rows. The
[Pascal campaign](properties/reports/pascal-scalar-fresh.json) matched
128 fresh requests. All three matched [96 replays](properties/reports/residue-replay.json)
including changed predicates and exact recordings. The 32 nonfailures
were skipped during replay. Pascal also matched both existing seeds
of joint-filter, affine-history, filtered-history, shifted-filter and
cdf-window. These comparisons overlap the supplemental reports.
The Pascal search applies to one scalar in the worker. The general
callback reducer and arbitrary-width inputs remain separate gaps.

### Ada scalar windows and long replay

GNAT 14.2 matched 398 of 1,020 [matrix requests](properties/reports/matrix.json),
up from 267. Complete families rose from 44 to 65. There were 622
errors and zero other observed differences. Ada matched all 995
[archived rows](properties/reports/ada-scalar-history.json) covering
980 distinct requests. The previous build refused all rows. It also
matched both seeds of joint-filter, shifted-filter, affine-history,
filtered-history, cdf-window, residue-filter and residue-wide. The
[drift test](properties/test_cancel_filter.py) checks those reports
separately. These cohorts overlap.

The [fresh campaign](properties/reports/ada-scalar-fresh.json) matched
128 programs across four families. [Replay](properties/reports/ada-scalar-replay.json)
matched 91 failures with exact blobs and 91 changed predicates. The
37 nonfailures had no failure recording. [Cancellation](properties/README.md#cancellation-inside-a-filtered-scalar-search)
covers wide intermediate products in scalar windows. The raw sampler
remains signed 128-bit. The new reducer is specific to scalar worker
programs. F328 covers unprojected replay beyond GNAT's arithmetic limit.

### C scalar arithmetic and C++ validation

The [boundary subsets](properties/README.md#scalar-cancellation-boundaries)
exposed a fixed-width product in the C worker and a narrowing conversion
in the standalone C++ validator. At 94e8bbc3 both matched 48 boundary
requests and 96 generated cancellation requests. Both retained their
[matrix](properties/reports/matrix.json) scores, C at 364 and C++ at
1,020. The matrix omits these particular interactions.

Both workers matched [1,123 archived rows](properties/reports/c-wide-history.json)
covering 1,108 distinct requests. The [varied budgets](properties/reports/c-wide-fresh.json)
produced [128 rows with 126 distinct requests](properties/reports/c-wide-comparison.json).
All 93 failure rows matched [exact replay and changed predicates](properties/reports/c-wide-replay.json).
The other 35 rows had no failure tape. These comparisons reuse input
families and are scored separately. C still has fixed-width raw choices
and divisors. Tuple coefficients have a separate limit.

### Pascal decimal filters

At 90d252ab the Pascal worker matched [56 projected health requests](properties/README.md#health-checks-on-wide-projections),
[48 cancellation boundaries](properties/reports/pascal-cancel-boundary.json)
and the two existing cancellation campaigns
[1503601](properties/reports/pascal-cancel-filter.json) and
[1503757](properties/reports/pascal-cancel-filter-fresh.json), each
48 requests. The matrix remained at 395 of 1,020.

The [archive](properties/reports/pascal-decimal-history.json) matched
1,251 rows covering 1,234 distinct requests. All [128 fresh programs](properties/reports/pascal-decimal-fresh.json)
matched. [Exact blob replay and changed predicates](properties/reports/pascal-decimal-replay.json)
matched for 93 failures. The remaining 35 had no failure recording.
These views overlap. The wider arithmetic applies to scalar projections
and filters. Raw failure search remains limited to 64-bit keys.

### Fortran projected generation and C divisor widths

At 3229b691 Fortran and C matched 56 [predicate removal requests](properties/README.md#removing-a-scalar-failure-predicate)
and 48 [divisor boundary requests](properties/reports/divisor-edge.json).
Fortran now also matches the two previously refused health campaigns
[1504301](properties/reports/fortran-projected-health.json) and
[1504417](properties/reports/fortran-projected-health-fresh.json),
the two cancellation campaigns
[1503601](properties/reports/fortran-cancel-filter.json) and
[1503757](properties/reports/fortran-cancel-filter-fresh.json) and all
[48 cancellation boundaries](properties/reports/fortran-cancel-boundary.json).
The matrix remains at 393 of 1,020 for Fortran and 364 for C.

Both matched [1,379 archived rows](properties/reports/release-history.json)
covering 1,362 distinct requests. The [varied-budget campaign](properties/reports/release-fresh.json)
produced [128 matching rows](properties/reports/release-same.json) with
126 distinct requests. [Exact blob replay and changed predicates](properties/reports/release-replay.json)
matched on all 96 failure rows. The 32 nonfailures had no failure tape.
These sets overlap. The raw sampler limits and Fortran's signed 64-bit
failure bounds remain. Tuple and list projections use separate paths.

### Masked distance and scalar projection

[Masked distance](properties/README.md#masked-distance) adds separate
search, replay and changed-window comparisons. The twelve native paths
share 198 distinct requests. All twelve now match every trace. COBOL initially matched 182 after
the cache repair, with 16 explicit generation errors at distant endpoints. Across
the first seeds and fixed regression it improved from 32 to 94 and then 102 matches
out of 102. This includes the same programs before and after the change.
[Mutation traces](properties/reports/masked-byte-control.json) isolate
the accepted flag and a raw candidate value. [Boundary controls](properties/reports/masked-boundary.json)
cover 19 additional inputs. Racket matched all and COBOL matched 11.
The corresponding [Python boundary comparison](properties/reports/masked-boundary-public.json)
checks callbacks and exception arguments. These supplemental subsets
do not change the ranked family count.

Racket 8.16 passed `sh implementations/racket/test.sh` with 763 compared
runs, 26,554 calls and 220 failure replays, including the standalone
corpus. Its [matrix](properties/reports/matrix.json) remained at 1,020
matches. COBOL kept 320 matches and 700 errors without trace differences.
On [fresh varied budgets](properties/reports/masked-fresh.json), COBOL,
Racket, Kotlin and Lua [matched all 128 rows](properties/reports/masked-same.json)
covering 127 distinct requests. All four matched [93 exact blob replays
and changes](properties/reports/masked-replay.json) per worker. The 35
nonfailures had no failure recording.
All four also matched [1,507 archived rows](properties/reports/masked-history.json)
from eleven earlier campaigns, covering 1,488 distinct requests. The
source hashes and per-file scores are checked alongside the new seeds.

### Distant cutoff

[Extending the cutoff generator](properties/README.md#distant-cutoff-and-integer-shrink)
adds 224 distinct requests beyond the original 224. All twelve sampled
native paths matched the two new batches. COBOL had refused 168 generation
requests and matched the other 56 replay requests before 63232812.
Original and native Python callbacks and outcomes matched on the same
inputs. No custom shrink target or distribution accuracy between all
tested endpoints is implied. The COBOL worker still rejects wide spans
whose nearest endpoint has magnitude in [2²⁰, 2⁵³), and wide spans
crossing zero. Its public paragraph API retains the smaller bound.

### Giant integer translation

With GCC 14.2 the extended C worker at e6f41068 gained 21 matches in
the [fixed matrix](properties/reports/matrix.json). Big integers, wide
offset failures, wide residues and both replay-block families reached
six each. The total is 385 of 1,020 across 64 complete families, with
635 errors. The default C build retains its original ABI. The extended
build requires consistent compile flags for its larger result buffer.

Of twelve paths in [giant-translation](properties/README.md#giant-integer-translation),
C, Racket, both native Python paths and both C++ paths matched every step. Ada, Pascal
and Fortran matched the four replay steps only. [Earlier C++ workers](properties/reports/giant-translation-intermediate.json) matched
the two raw steps and span. Kotlin, Lua and COBOL returned errors on every
translation input. The [signed boundary](properties/reports/giant-boundary.json)
scores these capabilities separately. C matched 18 of 24, refusing raw
inputs outside signed 1088 bits. The Python comparisons matched all 277
distinct callback requests. See F334.

The extended C worker matched [4,657 archived rows](properties/reports/giant-history.json)
from 20 reports with 4,651 distinct inputs and [three saved block witnesses](properties/reports/giant-block-witnesses.json).
The [fresh campaign](properties/reports/giant-fresh.json) matched 240
rows with 239 distinct requests. [Replay](properties/reports/giant-replay.json)
matched 181 failure blobs and their changed predicates. The other 59
rows had no failure recording. These supplemental runs leave general
wide-span shrinking and arbitrary precision open.

### Wide tuple transfers and failure windows

The [giant-copy law](properties/README.md#wide-tuple-transfers) adds 192
distinct generated requests and 21 singleton checks. F335 separates a
raw bound refusal from refusal of replay predicates. Both C++ workers
went from 6 and 9 matches per 96 respectively to 96 each on both seeds.
The shared C++ engine now serves both paths through signed, unsigned
and GMP generators. C, Racket and both Python workers also matched all
213 requests. The Python public comparisons cover the same inputs.

The earlier Ada worker matched 18 then 10 of 96, Pascal 2 per seed, Kotlin and Lua 12
each, Fortran and COBOL zero. On the [singleton checks](properties/reports/giant-copy-edge.json),
the earlier Ada worker matched 7, Pascal 2, Kotlin 9, Lua 6, Fortran 1 and COBOL 3 of 21.
Generation and replay errors remain in each denominator.

Both C++ paths matched [496 archived rows](properties/reports/giant-copy-history.json)
with 492 distinct inputs and [160 new requests](properties/reports/giant-copy-same.json).
[Replay](properties/reports/giant-copy-replay.json) matched 77 exact
blobs and their changed predicates per path. The other 83 rows had no
failure recording. The 1,020-program matrix is scored separately.
Tuple failure search and heterogeneous ordering remain open.

### Replacing forced choices and comparing nested prefixes

Initially ten of twelve paths matched all 149 [inner-prefix requests](properties/README.md#nested-prefix-replay).
The earlier Pascal and Fortran workers returned replay errors on all of them. F336 reduces
the issue to an empty tape and one forced Boolean. Original and native
Python callbacks agreed on the same 149 inputs. The two C++ frontends
share one replay engine. Ada now replays through its recording callback.

The same three workers reran 877 distinct earlier requests. Both C++
paths matched every expected outcome. Ada matched the [singleton
boundary](properties/reports/inner-giant-copy-edge.json) and 36 of 96
on each [wide transfer seed](properties/reports/inner-giant-copy.json)
including the [second seed](properties/reports/inner-giant-copy-fresh.json).
Raw values beyond signed 128 bits remain unsupported by this Ada callback.
The [ordinary type and exhaustion checks](properties/reports/inner-flag-errors.json)
credit refusal only after a successful unedited replay.

The [fresh campaign](properties/reports/inner-same.json) matched 200
distinct requests per path. [Exact replay](properties/reports/inner-replay.json)
matched 84 failure recordings and their changed predicates per worker.
The 116 nonfailures supplied no replay blob. The separate 1,020-program
matrix remains at 398 for Ada and 1,020 per C++ path.

### Releasing a forced Boolean

Initially eleven of twelve native paths matched all 173 distinct [flag-release
requests](properties/README.md#forcing-and-releasing-a-boolean).
The previous Fortran worker returned errors throughout. F337 records the single-flag case.
The [first](properties/reports/flag-chain.json) and
[second](properties/reports/flag-chain-fresh.json) seeds each include
twelve full and twelve shortened recordings. Together with the
[singleton](properties/reports/flag-chain-edge.json), these give 49
chains per path using each worker's own returned bytes. Chains and Python
callback comparisons reuse the same requests.

Free Pascal's ReplayPrefix consumes the current draw sequence. Replay
retains strict layout checking. Pascal now matches all 149 earlier
[nested prefix requests](properties/reports/pascal-inner-prefix.json)
and all 21 [singleton cancellation checks](properties/reports/pascal-giant-copy-edge.json).
On both [wide transfer](properties/reports/pascal-giant-copy.json)
[seeds](properties/reports/pascal-giant-copy-fresh.json), it matches 36 of 96.
Raw callback integers outside signed 128 bits remain unsupported.
The 1,020-program matrix remains at 395 matches.

[Same-input comparison](properties/reports/flag-release-same.json)
matched 200 fresh and 200 earlier requests, all distinct. Pascal matched
[179 failure recordings](properties/reports/flag-release-replay.json)
with exact bytes and changed predicates. The other 221 runs supplied
no failure recording.

### Integer and Boolean record types

All twelve measured paths matched the 124 [typed-slot requests](properties/README.md#retyping-a-choice-without-changing-its-numeric-value).
Of these, 25 repeat the parent law at the same seeds. F338 reduces
the difference to one forced false replacing integer zero. The original
and native Python callbacks matched on the same requests.

Fortran now matches all 149 nested prefix requests, all 173 flag-release
requests and all 49 chains. The [first](properties/reports/fortran-flag-chain.json),
[second](properties/reports/fortran-flag-chain-fresh.json) and
[singleton](properties/reports/fortran-flag-chain-edge.json) chain reports
reuse the flag-release inputs. The [singleton cancellation checks](properties/reports/fortran-giant-copy-edge.json)
matched 21 of 21. Fortran matched 36 of 96 transfers on
[each](properties/reports/fortran-giant-copy.json)
[seed](properties/reports/fortran-giant-copy-fresh.json). The raw choices
outside signed 128 bits remain unsupported. The general matrix remains
at 393 matches out of 1,020 programs.

The [same-input campaign](properties/reports/typed-slot-same.json)
matched 200 fresh and 400 archived requests. All 600 were distinct.
Fortran matched [265 exact failure recordings](properties/reports/typed-slot-replay.json)
and the changed predicates. The other 335 runs supplied no failure blob.

### Signed sampler dispatch and Kotlin raw choices

The [width-switch law](properties/README.md#width-switch) compares
both signed 128-bit limits with the first bound outside each one.
Seven of twelve paths matched all 120 requests across seeds 1512101
and 1512257. Ada, Pascal and Fortran matched only touch. Lua and COBOL
matched none. Both Python callback comparisons matched every subset.
These results remain separate from the general matrix.

Kotlin moved from 474 to 546 exact matches out of 1,020 matrix inputs.
Twelve families gained six each. F339 tracks the raw-choice limit.
The retained Kotlin checks reuse the original inputs and replace the
corresponding Kotlin rows in the site tables.

| Retained law | First seed | Second seed | Boundary |
|---|---|---|---|
| Giant copy | [96/96](properties/reports/kotlin-giant-copy.json) | [96/96](properties/reports/kotlin-giant-copy-fresh.json) | [21/21](properties/reports/kotlin-giant-copy-edge.json) |
| Giant translation | [132/132](properties/reports/kotlin-giant-translation.json) | [132/132](properties/reports/kotlin-giant-translation-fresh.json) | [24/24](properties/reports/kotlin-giant-boundary.json) |

The [same-input comparison](properties/reports/width-switch-same.json)
matched 160 fresh and 400 archived rows, with 559 distinct inputs.
[Exact replay and changed predicates](properties/reports/width-switch-replay.json)
matched for all 338 failure rows. The other 222 supplied no failure blob.
The worker still limits specialized list, dependent and counted generators
to Long bounds. Arbitrary structured shrinking remains open.

### Dynamic integer widths and F340

The [dependent-switch law](properties/README.md#dynamic-integer-widths)
adds 121 distinct requests beyond the 133 in dependent-history.
The 137 public Python requests include those 121 and 16 stale tapes.
Both Python APIs agreed on all of them. These results stay separate
from the ranked matrix.

Kotlin and both C++ workers joined C, Racket and both native Python
paths in matching all 121. Ada and Fortran matched 16 each, Pascal
matched eight, Lua matched three and COBOL matched none. Some Ada
and Pascal filters return pass where the pinned callback rejects.
The reports distinguish verdict differences, worker errors and replay
errors. General shrinking of dependent failures remains open.

The updated workers also matched the [first](properties/reports/retained-dependent-history.json)
and [second](properties/reports/retained-dependent-history-fresh.json)
older seeds. Their [same-input recheck](properties/reports/dependent-switch-same.json)
matched 192 fresh and 477 archived rows each, covering 663 distinct
inputs. Both C++ paths retained 1,020 of 1,020 ranked matches.
Kotlin moved from 546 to 556 with gains in dependent-pool,
dependent-span and dependent-unsigned. Specialized Kotlin list and
counted bounds still use Long.

### Dependent filter termination and F341

The [dependent-health law](properties/README.md#dependent-health-checks)
scores 48 generated requests plus four exhaustion requests. Nine paths
matched all 52. Lua matched 36 and refused the 16 wide requests.
Fortran and COBOL refused all 52. Original and native Python agreed on
the same 52 callback sequences and termination statuses.

Ada and Pascal each matched 96 of 121 earlier dependent-switch requests.
This includes all 70 replays with the same or changed predicates.
Each worker also refused all 16 stale third choices. Generation outside
signed 128-bit bounds accounts for the 25 remaining errors per worker.
The updated rows replace previous measurements on identical inputs.

| Recheck | First seed | Second seed | Adjacent integers |
|---|---|---|---|
| Dependent history | [70/70](properties/reports/health-dependent-history.json) | [70/70](properties/reports/health-dependent-history-fresh.json) | — |
| Dynamic widths | [44/56](properties/reports/health-dependent-switch.json) | [44/56](properties/reports/health-dependent-switch-fresh.json) | [8/9](properties/reports/health-dependent-switch-edge.json) |

The [generation campaign](properties/reports/dependent-health-same.json)
matched all 192 new and 669 earlier rows on both workers. There were
854 distinct requests. The general matrix stayed at 398/1,020 for
Ada and 395/1,020 for Pascal. Dependent shrink traces remain open.

### Filtered dependent failures

[The search law](properties/README.md#dependent-failure-search) scores
nine failures independently of replay. Across twelve paths, C++ from
scratch and Racket differed in trace length. Ten workers returned errors
on search. Eleven paths nevertheless reproduced the [adjacent recording](properties/reports/dependent-failure-edge.json).
[Original and native Python](properties/reports/dependent-failure-public-edge.json)
first disagree on callback three. The oracle previously tried to read
missing choice nodes during confirmation. F342 preserves that regression.

| Fortran subset | First seed | Fresh seed | Boundary |
|---|---|---|---|
| Filtered search law, all steps | [19/24](properties/reports/dependent-failure.json) | [19/24](properties/reports/dependent-failure-fresh.json) | [5/6](properties/reports/dependent-failure-edge.json) |
| Health and exhaustion | [24/24](properties/reports/fortran-dependent-health.json) | [24/24](properties/reports/fortran-dependent-health-fresh.json) | [4/4](properties/reports/fortran-dependent-health-edge.json) |
| Switching widths | [44/56](properties/reports/fortran-dependent-switch.json) | [44/56](properties/reports/fortran-dependent-switch-fresh.json) | [8/9](properties/reports/fortran-dependent-switch-edge.json) |
| Earlier intervals | [70/70](properties/reports/fortran-dependent-history.json) | [70/70](properties/reports/fortran-dependent-history-fresh.json) | No boundary batch |

Fortran matched all 36 replay steps in the search law. Generation beyond
signed 128-bit bounds and dependent shrinking remain open. The general
matrix stayed at 393/1,020. A [separate comparison](properties/reports/dependent-failure-same.json)
matched 192 new and 861 earlier generation requests, 1,046 distinct.

### Dependent replay with two filters

[Dependent filter replay](properties/README.md#dependent-filter-replay)
checks whether the third draw reached the assertion. The two generated
batches repeat one seven-step history. Together with the reversed zero
boundary they cover 84 distinct requests in 91 rows per path.

| Paths | [1516101](properties/reports/dependent-gate.json) | [1516257](properties/reports/dependent-gate-fresh.json) | [F343](properties/reports/dependent-gate-edge.json) |
|---|---|---|---|
| Ada, Pascal, Fortran, C++ and adapted C++, each | 24 → 42/42 | 24 → 42/42 | 4 → 7/7 |
| C, Kotlin, Python, Python frontend and Racket, each | 42/42 | 42/42 | 7/7 |
| Lua | 7/42 | 7/42 | 7/7 |
| COBOL | 0/42 | 0/42 | 0/7 |

The earlier Lua worker missed five wide histories per generated seed. COBOL returns
errors throughout. The [five updated workers](properties/reports/dependent-gate-replay.json)
also matched nine earlier recordings and nine predicate edits each.
Those rechecks reuse F342 inputs. Dependent shrinking remains open.

### Mixed signed and unsigned replay and inverse CDF rounding

The [mixed-width replay law](properties/README.md#mixed-width-dependent-replay)
and [rounding law](properties/README.md#rounding-dependent-integers)
cover F344 and F345. Eleven paths matched all steps in each law.
The earlier COBOL worker returned errors throughout. Lua now preserves signed and unsigned
choice bytes on replay and rounds the fractional part of inverse CDF
samples. Its generation limits still apply.

| Lua evidence | First seed | Fresh seed | Boundary |
|---|---|---|---|
| Mixed-width recordings | [0 → 42/42](properties/reports/dependent-width.json) | [0 → 42/42](properties/reports/dependent-width-fresh.json) | [0 → 7/7](properties/reports/dependent-width-edge.json) |
| Odd integer rounding | [8 → 20/20](properties/reports/dependent-round.json) | [9 → 20/20](properties/reports/dependent-round-fresh.json) | [4 → 10/10](properties/reports/dependent-round-edge.json) |
| Earlier filter recordings | [42/42](properties/reports/lua-dependent-gate.json) | [42/42](properties/reports/lua-dependent-gate-fresh.json) | [7/7](properties/reports/lua-dependent-gate-edge.json) |
| Filtered failure histories | [17/24](properties/reports/lua-dependent-failure.json) | [17/24](properties/reports/lua-dependent-failure-fresh.json) | [5/6](properties/reports/lua-dependent-failure-edge.json) |
| Width switching | [32/56](properties/reports/lua-dependent-switch.json) | [32/56](properties/reports/lua-dependent-switch-fresh.json) | [7/9](properties/reports/lua-dependent-switch-edge.json) |
| Earlier intervals | [70/70](properties/reports/lua-dependent-history.json) | [70/70](properties/reports/lua-dependent-history-fresh.json) | No boundary batch |

The [strict recheck](properties/reports/dependent-width-replay.json)
matched all nine F342 recordings and edits. The same 80 scalar witnesses
also passed [wide replay](properties/reports/lua-wide-replay-basic.json),
[nested suffixes](properties/reports/lua-wide-replay-suffix.json)
and [zlib framing](properties/reports/lua-wide-replay-streams.json).
These results overlap and stay separate from the general matrix, which
remains at 474/1,020.

Generation at seed 1517423 produced 72 requests and four reductions.
The [earlier worker](properties/reports/dependent-width-same.json)
matched 50 of those 76 rows. The [rerun](properties/reports/dependent-round-same.json)
matched 52, including the original rounding discrepancy and its reduction.
Across eight campaigns the rerun matched 741 of 1,129 rows covering
1,121 distinct inputs. All 388 misses were errors. Wide generation
and exact dependent shrink traces remain open.

### Decimal dependent replay in COBOL

In the first COBOL rerun, eleven of twelve workers matched all 102 scored requests for
[decimal dependent intervals](properties/README.md#decimal-dependent-intervals).
C matched 90. Two programs exceeded its 1,088-bit limit at exponent 329.
The 51 compatibility calls include 17 repeats of the collapse input,
giving 136 distinct requests overall. The [bound mutations](properties/reports/dependent-decimal-control.json)
exposed eight stale values below the interval and sixteen above it,
including eight singleton cases.

| COBOL evidence | First seed | Fresh seed | Boundary |
|---|---|---|---|
| Decimal intervals | [48/48](properties/reports/dependent-decimal.json) | [48/48](properties/reports/dependent-decimal-fresh.json) | [6/6](properties/reports/dependent-decimal-edge.json) |
| Earlier intervals | [40/70](properties/reports/cobol-dependent-history.json) | [40/70](properties/reports/cobol-dependent-history-fresh.json) | No boundary batch |
| Width switching | [32/56](properties/reports/cobol-dependent-switch.json) | [32/56](properties/reports/cobol-dependent-switch-fresh.json) | [6/9](properties/reports/cobol-dependent-switch-edge.json) |
| Filter recordings | [42/42](properties/reports/cobol-dependent-gate.json) | [42/42](properties/reports/cobol-dependent-gate-fresh.json) | [7/7](properties/reports/cobol-dependent-gate-edge.json) |
| Mixed-width recordings | [42/42](properties/reports/cobol-dependent-width.json) | [42/42](properties/reports/cobol-dependent-width-fresh.json) | [7/7](properties/reports/cobol-dependent-width-edge.json) |
| Odd integer rounding | [8/20](properties/reports/cobol-dependent-round.json) | [8/20](properties/reports/cobol-dependent-round-fresh.json) | [4/10](properties/reports/cobol-dependent-round-edge.json) |
| Filtered failure histories | [16/24](properties/reports/cobol-dependent-failure.json) | [16/24](properties/reports/cobol-dependent-failure-fresh.json) | [4/6](properties/reports/cobol-dependent-failure-edge.json) |

The [strict recheck](properties/reports/dependent-decimal-replay.json)
matched all nine F342 blobs and all nine changed predicates. These checks
overlap the histories and stay separate from the general matrix.
COBOL remains at 320/1,020. Dependent generation and shrink search remain open.

### Signed limits in C dependent replay

All twelve workers matched the [binary profile](properties/README.md#signed-limits-in-dependent-intervals)
at both signs of four integer widths and on F347. The C worker now
compares the decoded values in decimal and returns canonical signed
bytes. The public callback type and generation limits are unchanged.

| C replay | First seed | Fresh seed | Boundary |
|---|---|---|---|
| Signed limits | [24 → 48/48](properties/reports/dependent-sign.json) | [24 → 48/48](properties/reports/dependent-sign-fresh.json) | [0 → 6/6](properties/reports/dependent-sign-edge.json) |
| Earlier decimal powers | [42 → 48/48](properties/reports/c-dependent-decimal.json) | [42 → 48/48](properties/reports/c-dependent-decimal-fresh.json) | [6/6](properties/reports/c-dependent-decimal-edge.json) |

Each profile scores 102 requests. Each has 136 distinct inputs including
compatibility controls. The [negative carry and sign byte mutations](properties/reports/dependent-sign-control.json)
lose different checks. All [nine historical recordings and changed predicates](properties/reports/dependent-sign-replay.json)
matched on strict replay. These overlapping checks do not increase the
general matrix score. Dependent failure search in C remains unsupported.

### Large divisors across replay and generation

All twelve workers matched the 136 distinct [dependent filter requests](properties/README.md#wide-divisors-on-dependent-replay)
after three repairs. C improved from 87, Lua from 51 and COBOL from 17.
Parity alone can reject an odd value without evaluating the divisor.
The retune subset changes only that divisor and requires rejection after
the same three draws. Original and native Python agreed on all 136
callback histories, including which retries reached the assertion.

| Evidence | First seed | Fresh seed | Boundary |
|---|---|---|---|
| Wide divisors, per worker | [64/64](properties/reports/dependent-modulus.json) | [64/64](properties/reports/dependent-modulus-fresh.json) | [8/8](properties/reports/dependent-modulus-edge.json) |
| COBOL after sharing the parser | [64/64](properties/reports/cobol-dependent-modulus.json) | [64/64](properties/reports/cobol-dependent-modulus-fresh.json) | [8/8](properties/reports/cobol-dependent-modulus-edge.json) |
| COBOL projected generation | [0 → 28/28](properties/reports/cobol-projected-release.json) | [0 → 28/28](properties/reports/cobol-projected-release-fresh.json) | [24 → 48/48](properties/reports/cobol-divisor-edge.json) on the separate affine boundary |

The [affine comparison](properties/reports/modulus-divisor-edge.json)
separates replay from generation. COBOL accepts up to 4,096 divisor
digits for scalar and affine programs and dependent replay, subject to
request size. Counted programs retain an 18-digit limit. Earlier Lua list
filters required machine integers before F350. C dependent generation still
refuses oversized divisors. The reruns and [nine historical failures](properties/reports/dependent-modulus-replay.json)
overlap previous evidence and stay outside the general matrix.

### Wide lists, order and recovery (F350–F351)

Pinned hegeltest 0.6.1 and libhegel 0.53.8. The [subset index](properties/README.md#wide-list-totals-and-replay-order)
maps the native histories, controls and original Python callback comparisons.

| Surface | Exact native evidence | Limits |
|---|---|---|
| [Wide replay](properties/reports/list-total.json) | 12/12 paths matched 104 checks each across two seeds and zero, up from four paths | 96 distinct requests. Zero repeats one history |
| [Order and recovery](properties/reports/list-order-fresh.json) | 12/12 matched both 48-step batches and eight seed-zero steps | Recovery is a protocol sequence. The seven public subsets compare Python only |
| [Wide generation](properties/reports/list-total-budget-fresh.json) | Eight initial paths and [Pascal](properties/reports/pascal-list-total-budget-fresh.json) matched 24/24 | Ada, COBOL and Fortran refused 24/24 each |
| [Archive](properties/reports/list-total-replay.json) | Per path, 1,126 exact failures, 1,126 changed predicates, 101 upper-window checks | 632 nonfailures skipped per path |

The paths are Ada, C, COBOL, both C++ workers, Fortran, Kotlin, Lua,
Pascal, both native Python paths and Racket. Both C++ paths also matched
the [existing exhaustion](properties/reports/cpp-list-exhaustion.json) and
[precision](properties/reports/cpp-list-precision-filter.json) histories
on both seeds. The [earlier adapted worker](properties/reports/cpp-list-exhaustion-before.json)
ignored the divisor. The from-scratch worker refused these programs.
These results overlap previous probes and add no ranking points.

### List copy scheduling (F352)

The [copy budget law](properties/README.md#list-copy-budgets) checks both
skipped and executed proposals across the tenth valid case. On hegeltest
0.6.1 and libhegel 0.53.8 the original Python callbacks and native Python
callbacks matched both generated batches and the two boundary histories.
Nine of twelve native workers matched every step. Ada, COBOL and Fortran
refused all 50 requests per worker. This evidence overlaps earlier list
work and adds no ranking points.

| Pascal subset | Earlier exact checks | After generation support |
|---|---|---|
| [Copy scheduling](properties/reports/list-copy-budget-before.json) | 0/50 | [20](properties/reports/list-copy-budget.json) + [20](properties/reports/list-copy-budget-fresh.json) + [10](properties/reports/list-copy-budget-edge.json) |
| [Variable schedules](properties/reports/pascal-list-schedule-before.json) | 120/192, replay only | [96](properties/reports/pascal-list-schedule.json) + [96](properties/reports/pascal-list-schedule-fresh.json) |
| [Filter exhaustion](properties/reports/pascal-list-exhaustion-before.json) | 0/36 | [18](properties/reports/pascal-list-exhaustion.json) + [18](properties/reports/pascal-list-exhaustion-fresh.json) |
| [Adjacent values](properties/reports/pascal-list-precision-filter-before.json) | 0/24 | [12](properties/reports/pascal-list-precision-filter.json) + [12](properties/reports/pascal-list-precision-filter-fresh.json) |
| [Wide totals](properties/reports/list-total-budget.json) | 0/24 | [12](properties/reports/pascal-list-total-budget.json) + [12](properties/reports/pascal-list-total-budget-fresh.json) |

The [varied-budget run](properties/reports/pascal-list-random.json) matched
640 generation requests. The [archive recheck](properties/reports/pascal-list-archive.json)
matched 1,126 blobs, 1,126 changed predicates and 101 upper-bound checks
after sharing event formatting. It skipped 632 nonfailures. Pascal list
failure search and shrinking remain open.

### Rejection fifty during copying (F353)

Nine of twelve workers matched [30 checks](properties/reports/list-late-health.json)
and [30 fresh checks](properties/reports/list-late-health-fresh.json). Ada,
COBOL and Fortran refused every request. Both Python callback paths
matched all six [subsets](properties/README.md#list-health-boundary).
There are 50 distinct inputs, outside the ranked matrix. The traces test
observable edits. They do not reveal each worker's internal provenance.

### Public failure histories (F354–F355)

| Public Python law | Native matches, seed 1530101 | Seed 1530259 | Remaining gap |
|---|---|---|---|
| Database reuse | [16/48](properties/reports/public-database.json) | [16/48](properties/reports/public-database-fresh.json) | Per batch 24 differing histories and eight unreached key isolation or deletion checks |
| Generated origins | [32/64](properties/reports/public-origins.json) | [32/64](properties/reports/public-origins-fresh.json) | Single and multiple reporting after a second origin appears in shrink |

These [independent models](properties/README.md#public-history-laws)
check the original before native scoring. Each pair of batches shares
one boundary history. These are public observations outside the matrix.
Explicit replay, persistence and failure discovery have distinct scores.

### Stateful retry and target search (F356–F357)

The [public API probes](properties/README.md#stateful-pool-retries-and-target-search)
pass the independent assertions on original Python 0.6.1 with core 0.53.8.
Native Python matches both batches for pool retry and target search. Both laws stay outside the ranking.

| Law | Exact at 1531101 | Exact at 1531259 | Distinct requests |
|---|---|---|---|
| Pool retry | [12/12](properties/reports/public-pool.json) | [12/12](properties/reports/public-pool-fresh.json) | 21 |
| Target search | [24/24](properties/reports/public-search.json) | [24/24](properties/reports/public-search-fresh.json) | 42 |

### Public recording edits (F358–F360)

The [24 subsets](properties/README.md#editing-a-generator-after-shrinking)
compare original and native Python. Each batch has four generated programs
per subset. Seeds [1532101](properties/reports/public-edits.json) and
[1532259](properties/reports/public-edits-fresh.json) share a boundary
history, with 168 distinct requests between them. Per batch the native
frontend matched 40/40 sample checks, 28/32 recursive checks and 16/24
Unicode checks. The eight trace mismatches and four unsupported category
requests remain visible. Both paths replayed the independently encoded
recordings. A successful replay cannot establish shrink equivalence.

### Phase masks, database order and float targets

Public Python histories, outside the ranking. Each column links a separate
batch of four histories per law. They share the k=2 boundary.

| Law | 1533101 | 1533259 | Limits per batch |
| --- | --- | --- | --- |
| F361 visibility | [44/44](properties/reports/public-visibility.json) | [44/44](properties/reports/public-visibility-fresh.json) | Includes replay of the emitted hint after an explicit failure. |
| F362 persistence | [0/84](properties/reports/public-persistence.json) | [0/84](properties/reports/public-persistence-fresh.json) | 12 store traces differ, 60 reuse steps miss callbacks, 12 deletion controls unreached. |
| F363 rounding | [72/72](properties/reports/public-rounding.json) | [72/72](properties/reports/public-rounding-fresh.json) | Binary32 and binary64 match in generation, targeting and replay. |

### Rejection and accounting

Original and native Python, four histories per batch with a shared
boundary. Large witnesses show excerpts. Digests and comparisons use
full callback sequences. The statistics projection excludes durations.
Health exceptions compare check identity and omit diagnostic prose.

| Law | 1534101 | 1534259 | Native limitation |
| --- | --- | --- | --- |
| F364 accounting | [20/20](properties/reports/public-accounting.json) | [20/20](properties/reports/public-accounting-fresh.json) | Both numeric readings survive a label collision. Timings excluded. |
| F365 health | [8/32](properties/reports/public-health.json) | [8/32](properties/reports/public-health-fresh.json) | Matches exhaustion and 1,000 spans. Overruns affect the filter budget and 1,001 spans still pass. |
| F366 repeat | [0/24](properties/reports/public-repeat.json) | [0/24](properties/reports/public-repeat-fresh.json) | All 24 attempts error before a step runs. |

### Collection consumption

Public Python histories outside the ranking. Four programs per batch
with a shared boundary. F367 and F368 share the projections law and
the same two composition controls. Count the law only once.

| Law | 1535101 | 1535259 | Scope |
| --- | --- | --- | --- |
| F367–368 projections | [68/68](properties/reports/public-projections.json) | [68/68](properties/reports/public-projections-fresh.json) | Fixed cardinality, separate bit keys or one joint key, dictionary key collisions and suffix consumption. |
| F369 iterator | [20/24](properties/reports/public-iterator.json) | [20/24](properties/reports/public-iterator-fresh.json) | The four shrink traces differ in each batch. All five replay subsets match. |

### Missing endpoints and score conversion

Public Python histories outside the ranking. The same boundary example
appears in both batches. F371 and F372 share a score law. Totals count
each step once per batch. Across batches there are 259 distinct omitted
requests and 112 score requests including settings.

| Law | 1536101 | 1536259 | Limits per batch |
| --- | --- | --- | --- |
| F370 omitted | [148/148](properties/reports/public-omitted.json) | [148/148](properties/reports/public-omitted-fresh.json) | Dependent filter replay with signed and converted bounds. |
| F371–372 scores | [64/64](properties/reports/public-scores.json) | [64/64](properties/reports/public-scores-fresh.json) | Converted scores, probes and changed replay predicates agree. |

### Target search at the upper bound

F373 compares two and five target probes, a rejected upward step and
a failure found before targeting. All 32 native Python steps in each
batch match. [1538211](properties/reports/public-frontier.json)
and [1538517](properties/reports/public-frontier-fresh.json) share a
boundary example. The regression also checks the original schedules
from seeds 1538863, 1539101 and 1539803. Correcting the input constraints
leaves the previous reports for search and scores unchanged.

### Failure identity and confirmation

Original and native Python histories, four examples per subset with a
shared boundary across batches. Each ratio compares full projected
histories. An error is included in the denominator. Invocation schedules
deliberately vary the property between calls. They make no prediction
about real thread interleavings or asynchronous failures.

| Law | 1541101 | 1541259 | Native limitations per batch |
| --- | --- | --- | --- |
| F374 identity | [52/96](properties/reports/public-identity.json) | [52/96](properties/reports/public-identity-fresh.json) | 40 distinct-origin traces differ. Four captured pairs are unreached. All supplied pairs and duplicate replays match. |
| F375–376 confirmation | [60/100](properties/reports/public-confirmation.json) | [60/100](properties/reports/public-confirmation-fresh.json) | All strict changes match. Quiet confirmation still differs. 20 graph inputs error before a callback. Stable confirmation and ordinary replay match. |
| F377 signals | [20/24](properties/reports/public-signals.json) | [20/24](properties/reports/public-signals-fresh.json) | Four nested shrinks report two instead of one. The four mixed-hint replay subsets match. |

### Graph replay paths

F378–F381 share one law. The two batches
[1542101](properties/reports/public-walks.json) and
[1542259](properties/reports/public-walks-fresh.json) each contain
264 distinct requests with one shared boundary history. In each batch
native Python matched all 132 ordinary recording steps. The 28 graph
creation attempts diverge during confirmation. All 104 supplied
graph replays errored before a callback. Scores include all 264 steps.
Branch checks use two specific path shapes, with integer translation
and nested spans. Concurrent clone execution and general graph
minimization remain open.

### Sequential machine replay

Original and native Python, four histories per batch with a shared
boundary. The pinned [attempt limit](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state_machine.rs#L486-L506)
uses the larger of 1,000 and ten times the step count until the first
success. It then uses ten times the step count. The attempts report
summarizes the long traces. Comparisons and digests include all rule
selections, checks, choices, spans and callbacks.

| Law | 1543101 | 1543259 | Native limitation |
| --- | --- | --- | --- |
| F382–383 rules | [68/68](properties/reports/public-rules.json) | [68/68](properties/reports/public-rules-fresh.json) | Weighted choices, rejections and invariant edits match. |
| F384 attempts | [52/52](properties/reports/public-attempts.json) | [52/52](properties/reports/public-attempts-fresh.json) | Retry counts and discarded spans match. No claim about concurrent scheduling. |

### Python observer delivery

| Law | 1544101 | 1544259 | Native limitation |
| --- | --- | --- | --- |
| F385–387 listeners | [40/40](properties/reports/public-listeners.json) | [40/40](properties/reports/public-listeners-fresh.json) | Listener scopes, exception handling and summary titles match. |

The second comparison is diagnostic and overlaps the first. Native Python
selects recipients at delivery and preserves a failing property when
a listener raises. Joined
producers exercise scope cleanup without requiring scheduler interleavings.

| Law | 1544101 | 1544259 | Native limitation |
| --- | --- | --- | --- |
| F388 reentrant | [48/48](properties/reports/public-reentrant.json) | [48/48](properties/reports/public-reentrant-fresh.json) | All 16 summary-triggered histories now run. Both recordings retain their owners. |

The two runs can save identical bytes. Compare owner, draw order, observed
phases, unraisable exception and both repaired replays separately.

### Competing Python objectives

| Law | 1545101 | 1545259 | Native limitation |
| --- | --- | --- | --- |
| F389–391 competition | [88/88](properties/reports/public-competition.json) | [88/88](properties/reports/public-competition-fresh.json) | All 22 subsets agree, including cross-label updates. |

The [label checks](antithesis/scratchbook/properties/competition.md) add
cross-label best updates, lexical ordering and shared budget boundaries to
the single-label search checks. Both remain outside the worker ranking.

| Law | 1546101 | 1546259 | Native limitation |
| --- | --- | --- | --- |
| F392–393 cadence | [32/32](properties/reports/public-cadence.json) | [32/32](properties/reports/public-cadence-fresh.json) | Both schedules and replay controls agree. |

[Large-budget schedules](antithesis/scratchbook/properties/cadence.md)
include early restarts on strict records. They do not cover nondeterministic
objectives or every path through a local maximum.

### Byte targets

| Law | 1547101 | 1547259 | Native limitation |
| --- | --- | --- | --- |
| F394–395 octets | [64/64](properties/reports/public-octets.json) | [64/64](properties/reports/public-octets-fresh.json) | Carries, leading zeros and shortened replay agree. |

The [byte law](antithesis/scratchbook/properties/octets.md) checks width
changes at equal numeric scores. Counts measure histories, including
repeated replay controls, outside the worker ranking.

### Target search across changing draw sequences

| Law | 1548101 | 1548261 | Native limitation |
| --- | --- | --- | --- |
| F396–398 suffix | [48/48](properties/reports/public-suffix.json) | [48/48](properties/reports/public-suffix-fresh.json) | Changes of length and choice type agree. |

[These histories](antithesis/scratchbook/properties/suffix.md) distinguish
interrupted draws from completed rejections and changes in sequence length
from changes in choice type. They do not affect worker scores.

### Shrinking alternating paths

| Law | 1549101 | 1549259 | Native limitation |
| --- | --- | --- | --- |
| F399–400 minima | [8/108](properties/reports/public-minima.json) | [8/108](properties/reports/public-minima-fresh.json) | 80 graph replay errors, 16 divergent graph captures and four flat shrink trace differences per batch. Both flat replay controls agree. |

The [alternating path model](antithesis/scratchbook/properties/minima.md)
checks the saved minimum on each path. Native Python saves flat recordings
and rejects the original graphs before entering the test. These histories
remain outside the worker ranking.

### Recursive shrink and continuation

| Law | 1550101 | 1550259 | Native limitation |
| --- | --- | --- | --- |
| F401–403 spines | [64/76](properties/reports/public-spines.json) | [64/76](properties/reports/public-spines-fresh.json) | In each batch all 12 shrink traces differed. All 64 replay histories agreed. |

Within the same 12 shrink histories per batch, all visible minima and
two saved recordings matched. These overlapping diagnostics add no
points. The [regression](antithesis/scratchbook/properties/spines.md)
also replays a native recording in both engines after changing the leaf
cap. It does not change the recursive worker ranking.

### Grammar generation and explicit terminals

| Law | 1551101 | 1551259 | Native limitation |
| --- | --- | --- | --- |
| F404–406 grammar | [4/56](properties/reports/public-grammar.json) | [4/56](properties/reports/public-grammar-fresh.json) | All 52 grammar histories per batch error at GrammarBuilder. Only the four plain-text controls agree. |

The [grammar histories](antithesis/scratchbook/properties/grammar.md)
compare silent terminal draws, Unicode size retries and the following
integer on the pinned Python frontend. Controls count only as transport
evidence and do not enter the worker ranking.

### Repeated times and instant precision

| Law | 1552101 | 1552259 | Native limitation |
| --- | --- | --- | --- |
| F407–409 clocks | [0/60](properties/reports/public-clocks.json) | [0/60](properties/reports/public-clocks-fresh.json) | All 60 histories per batch error at the missing ZonedSpec before the datetime returns. |

The [clock histories](antithesis/scratchbook/properties/clocks.md)
exercise deterministic transitions and fixed offsets without the host
time zone database. They remain outside the worker ranking.

The [Python entry index](properties/reports/python-history-surface.json)
maps primary public-history examples to original and native function bodies.
[Scope and replay](properties/README.md#python-function-entries) cover the
inventory and trace check. Entries guide discovery only. Counts of ranked
worker families, law sections and subset outcomes are unchanged by this index.

### Selection replay and shrink order

The [selection law](properties/README.md#selection-identity-continuation-and-shrink-order-f413f415)
compares the original Python 0.6.1 frontend with the native adaptation.
Track F415 under shrink scheduling and observation delivery. The
[two-object witness](properties/reports/public-picks.json) diverges
on the second callback even with equal counts. The repeated reference
witness also exposes interrupted selection. All three shrink subsets
match the saved minimum and blob while missing exact traces. Generation
and changed-predicate replay match in these batches. No worker score changes.

### Optional field observations

[F416–F418](properties/README.md#optional-fields-and-observation-collisions-f416f418)
compare typed dictionary entries with their observation representation.
Original Python and the native adaptation both lose colliding key types
during observation conversion. Keep that shared reporting limitation
separate from the native shrink trace discrepancy on nullable fields.

### Numeric set representatives

[F419–F421](properties/README.md#set-representatives-and-finite-sampling-f419f421)
add Python comparisons for retained types, signed zeros, population
exhaustion and sample replacement. Both paths replay the typed predicates.
F421 keeps the native shrink callback and observation differences open
even when signed zeros and final recordings match.

### Decorated Python methods

[F422–F424](properties/README.md#decorator-snapshots-and-receiver-binding-f422f424)
exercise test, explicit_test_case and reproduce_failure through bound
methods and unbound wrappers. Both frontends mishandle an unbound
keyword receiver after accepting the call signature. Summary delivery matches in all 60 cases per batch. Keep exact scores separate from the comparison
that excludes statistics.

### Decorated machine dispatch

[F425–F427](properties/README.md#decorated-machines-and-settings-recovery-f425f427)
extend the sequential checks through inherited methods, decorated tests,
class construction and partial overrides. Original Python reaches the
rule and invariant bodies. Native Python matches 84/84 steps per batch, including the two validation controls. These steps earn no worker credit.

### Character and pattern replay

[F428–F430](properties/README.md#character-and-pattern-replay-f428f430)
compare Unicode, Latin-1 byte patterns and singleton character domains.
Native Python lacks StringGenerator.regex and omits repeated callbacks
and the final observation on the tested character failures. Its matching
text and character replay controls carry no credit for regex support.

### Signed time counts

[F431–F433](properties/README.md#signed-temporal-grids-f431f433)
compare UTC instant origin clamping, signed durations and offset
granularity under changed replay. The native Python adaptation lacks
validate_timestamp, validate_duration and validate_offset. Keep those
errors separate from the matching raw integer transport checks.

### Calendar and time replay

[F434–F436](properties/README.md#calendar-adjustment-and-silent-zones-f434f436)
compare leap-day adjustment, silent zones and local time precision.
Native Python matches weekday range validation. DateOptions, validate_date,
validate_time and validate_offset remain missing. The offset capability
gap also affects F432. No cross-suite total counts it twice.

### Generator printing

[F437–F439](properties/README.md#rendering-and-failure-ownership-f437f439)
check printable wrappers, composite dispatch and exception recovery in
Python. A caught printer error leaves the next integer in the choice
recording but hides it from the report in both paths. Preserve that
observation as a frontend issue pending upstream review.

### Empty alternatives

[F440–F442](properties/README.md#alternative-selection-and-rejection-f440f442)
compare branch normalization, selector reuse, health checks and exhaustion.
Keep the missing native Python Unsatisfiable exception separate from
message differences when a wrapped empty alternative consumes a choice.

### Typed address replay

[F443–F445](properties/README.md#public-addresses-and-uuids-f443f445)
exercise Python public UUID and IP constructors, absolute IPv6 network
bounds and suffix positions. Native Python still differs on the
floating-point version diagnostic. General shrinking remains open.

### Internet string boundaries

[F446–F448](properties/README.md#domain-email-and-url-boundaries-f446f448)
track three missing native Python string generators. Pinned domain
generation can omit every label and contradict the upstream dot check.
Keep that finding separate from the native capability errors. Compare
whole email length against its valid parts and URL fragment flags
against path escaping.

### Span signs and zone names

[F449–F451](properties/README.md#calendar-spans-and-zone-names-f449f451)
distinguish signed bounds from recorded magnitudes, check when a sign bit
is required and preserve a following zone choice. Native Python passes
three argument validation controls. Span and zone execution remain open.

### Changing zone sources

[F452–F454](properties/README.md#zone-source-snapshots-f452f454)
separate a name snapshot from datetime lookup through a retained source.
The native default setter and restoration controls match. Keep missing
source registration, bundled version reporting and zoned specifications
visible separately from those controls.

### Clone schedules and pool access

[F455–F457](properties/README.md#worker-labels-and-shared-pools-f455f457)
track worker attribution, consuming filters and pool balances on two
clone streams. Native Python matches 96/96 steps per batch after elapsed milliseconds are removed. These controlled schedules do not measure contention.

### Command-line invocation

[F458–F460](properties/README.md#command-line-replay-and-printer-dispatch-f458f460)
check the one-case entry point, replay order, usage errors and custom
printer arguments. Native Python still lacks the setting parser used
by main. Treat engine version strings as implementation identity.

### Filtered document output

[F461–F463](properties/README.md#filtered-documents-f461f463)
separate choice consumption from deferred output. Native Python can
keep rejected descendants live and alter a finished document through
a disabled printer. Preserve the direct and nested controls separately.

### Settings profile replacement

[F464–F466](properties/README.md#settings-profiles-f464f466) exercise
late defaults, captured settings, derived profiles, failed changes and
replay with all phases disabled. The Python paths agree on recovery
in these cases. The unknown-profile diagnostic matches, including the list of known names.

### Observation metadata and discarded probes

[F467–F469](properties/README.md#observation-metadata-f467f469)
match 44/44 steps per batch after restoring pass and candidate metadata
in the 16 scalar shrink comparisons. Each engine stores its own
callback metadata consistently.

### Multiple failure partitions

[F470–F472](properties/README.md#multiple-failure-partitions-f470f472)
extend the supplied-recording checks with group derivation, suppression,
leaf identity and control-only groups. Both Python paths matched 56/56
steps per batch. Keep the F278 reproducer regression separate.

### Yearly clock transitions

[F473–F475](properties/README.md#annual-zone-rules-f473f475) compare
three yearly rule forms, signed transition clocks, wall-time ambiguity
and replacement. Both Python paths reject the sampled invalid rules.
The native engine lacks add_zone. Its downstream queries remain untested.

### Zone loading and cache lifetime

[F476–F478](properties/README.md#lazy-zone-loading-f476f478) check
declaration, missing and cached values, aliases, cause identity and
when versions and offsets are read. Native Python matches version
capture. Its engine lacks timezone_offset_at, add_tzif and add_oracle.

### Conditional sequence output

[F479–F481](properties/README.md#conditional-sequence-output-f479f481)
track nested break boundaries, indentation and retained comments.
Native Python matches the sampled silent and disabled draws but
differs on comment placement and the width-seven boundary.

### Phase selection at the rejection cutoff

[F482–F484](properties/README.md#phase-and-health-complements-f482f484)
distinguish the 50th and 51st input, primary and chained health failures,
and explicit cases bypassed by replay. Keep the native diagnostic
difference in the exact score. The inventory covers selected Python
entry points and does not establish complete behavioral coverage.

[Float transfer F485–487](antithesis/scratchbook/properties/float-transfer.md)
adds separate replay evidence for signaling payloads, midpoint bounds
and overflow remapping. Eight paths matched both campaigns including
Racket. Seven errored on controls. Other paths remain unmeasured here.
The 11 overlapping subsets stay outside the ranked family totals.

[Float collision F488–490](antithesis/scratchbook/properties/float-collision.md)
now matches all 11 subsets on both Python paths. Both C++ paths, Java,
Go and TypeScript still return +0 for negative integer and −0 ceilings.
Racket now preserves negative integers and −0. Ada, C, COBOL, Fortran,
Kotlin, Lua and Pascal error on valid controls.

[Public float ceilings F491–493](antithesis/scratchbook/properties/ceilings.md)
show an upstream inconsistency between raw admission and the final
projected value with subnormals disabled. Python now matches the pinned
behavior on all 16 subsets, including that inconsistency.

[Float floors F494–496](antithesis/scratchbook/properties/floors.md)
and [independent permissions F497–498](antithesis/scratchbook/properties/specials.md)
match on 21 and 16 public steps and 18 and 15 direct steps respectively.
[Earlier discrepancies](properties/reports/python-float-before/) remain
available. The two paths share an engine. No ranking points were added.

[F499–500](antithesis/scratchbook/properties/zero-projection.md)
separate floor and ceiling sign loss. All eight workers accepting the
valid tuples reject the two opposite-sign raw zeros after tightening
a bound. Seven paths error on valid controls.


Racket now passes all nine signed-zero and 11 float-collision subsets
on both seeds, including changed-predicate callback replay on the saved
tuple. [Earlier failures](properties/reports/racket-zero-before/) remain
available. Both Python paths matched throughout the paired zero test.
Both C++ paths, Go, Java and TypeScript initially lost a negative zero on
either side. The 33-family Racket floor and its negative control reran
unchanged.

[F501–502](antithesis/scratchbook/properties/float-plateau.md) add
adjacent binary32 ceilings around paired binary64 rounding ties. The
first comparison found five workers returning values above the ceiling
on half, below and tie. Seven workers errored on valid controls.

The [endpoint repair](properties/check_endpoints.py) restores the bound
after rounding the product and adding the floor. All eight paths accepting
these controls match both histories of all three laws. See the
[before reports](properties/reports/endpoint-before/) for Go, Java,
TypeScript and the two C++ frontends sharing one engine. The seven error
paths remain open. These targeted histories do not change ranked scores.

[F503–504](antithesis/scratchbook/properties/float-slots.md) compare mixed
numeric slots. Initially eight paths accepted both numeric controls,
twelve replaced the float with a forced Boolean and all fifteen read
the replacement. Each rejection needs a valid control and a successful retry.

Lua now handles [float replay](properties/README.md#lua-float-replay).
Nine of fifteen workers matched all five paired laws. Six still error
on float controls. Lua generation remains open on all four sampled
families. Replay agreement does not extend to sampling or shrinking.

[F505–506](antithesis/scratchbook/properties/float-stream.md) track
float sampling through later draws. Initially eight of fifteen workers
matched all nine subsets. Lua matched only replay and tightening.

Lua generation now matches the [float stream checks](properties/README.md#lua-float-generation)
including the original 48 errors. Nine of fifteen paths match both seeds
and all nine subsets. Six still error on float controls. Lua float
shrinking and general mixed-tuple filtering remain open.

[F507–508](antithesis/scratchbook/properties/float-shrink.md) expose
scalar float shrinking. Initially none of fifteen workers matched the
whole history. Seven matched the failing replay and all seven incorrectly
kept reporting failure under the changed predicate.

[Lua scalar float reduction](properties/README.md#lua-float-windows)
and both Python paths match all nine subsets. Twelve paths remain incomplete. Mixed
programs and large or nonfinite failing choices remain open on Lua.

F509–510 require the raw integer surviving binary32 rounding to replay at
binary64 precision under both the original threshold and the saved integer.
Keep the [midpoint law](properties/float_midpoint.py) separate from F508,
which checks decisions on equal callbacks within a single search.

[F511–512](antithesis/scratchbook/properties/float-verdict.md) require
a completed scalar replay to evaluate the failure window on the projected
callback. Match the raw tape separately, even when the sign changes.

The [generated winner reruns](properties/README.md#replaying-generated-winners)
also cover a one-step threshold change. Nine paths match all scalar float
replay steps on these samples. Only Lua and the two Python paths match the
complete F507–510 searches. Tuple predicates on floats remain separate.

[F513–514](antithesis/scratchbook/properties/float-product.md) require
lexicographic comparison of projected floats inside products. A reached
NaN makes an ordered comparison false. A skipped one has no effect.
Check the failure origin before crediting a matching callback trace.

Nine paths matched [float tuple replays](properties/README.md#float-tuple-replay-repairs).
Six returned errors. The recorded search cases give no native generation
or shrink credit. Exact tuple search and nonnumeric comparison remain open.

[F515–516](antithesis/scratchbook/properties/float-shape.md) pair scalar
and singleton replays. Validate raw choices against the effective bounds
before projection, then compare projected callbacks to exact thresholds.

[F517](antithesis/scratchbook/properties/float-overflow.md) extends the
shape law to signed overflow. Check both raw signs, both public widths
and the exact integer frontier with no upper threshold. Nine of 15
paths matched. Six returned errors on every supplied tape.

[F518](antithesis/scratchbook/properties/float-thirds.md) requires
separate rounding of the scaled range before adding the floor. Compare
the asymmetric residuals and both equivalent endpoint spellings.

The [Kotlin recheck](properties/reports/kotlin-floats.json) supersedes
the Kotlin replay rows for 14 float laws through F518. All 3,302 replay
steps matched. The 240 generation and shrink requests remain errors.
Ten paths now match F515–518. Ada, C, COBOL, Fortran and Pascal still
error on the valid inputs. These unranked probes overlap other campaigns.

[F519](antithesis/scratchbook/properties/float-copy.md) checks the raw
donor sequence after the tenth valid tuple. Equal projected values
must preserve distinct serialized choices through copying and replay.

The [F519 recheck](properties/README.md#raw-float-span-copies) moves both
C++ paths, both Python paths and Lua to exact on both seeds. Nine of 15
paths matched all steps. Kotlin matched the six replay subsets.

[Kotlin sampling](properties/README.md#kotlin-float-generation) now
matches both seeds for F505–506 and F519 and 1,404 distinct generated
requests. The midpoint and shrink campaigns still have 224 Kotlin
errors on failing searches. The 16 passing requests match. No new
matrix run or credit is implied by these campaigns.

[F520](antithesis/scratchbook/properties/float-zero-search.md) requires
both zero signs to retain their own search cache entries. Compare each
attempt and its acceptance before comparing the shared failure blob.

[Kotlin scalar reduction](properties/README.md#kotlin-scalar-float-shrinking)
now matches the 224 previously errored searches and all 168 F520 steps.
Multiple choices, large magnitudes and nonfinite shrinking remain open.

[F521](antithesis/scratchbook/properties/float-infinity.md) follows a
positive infinity failure through the binary64 maximum probe, a threshold
change above binary32 range and three replays of the original tape.
[Seven subsets](properties/README.md#infinity-to-finite-shrink-and-replay-f521)
expose the gap between search and replay on the same paths.

[Python F521 reruns](properties/README.md#python-infinity-reruns) match
both original cohorts through the direct and adapted paths. Initial NaN
failures and negative infinity are outside these results.

[F522](properties/README.md#negative-infinity-and-changed-predicates-f522)
extends scalar float windows to absolute and negated public draws.
It checks the sign of the raw finite probe after accepting or rejecting
positive infinity and the effect of both zero ceilings.

[Python F522 reruns](properties/README.md#python-negative-infinity-reruns)
match all six subsets through both paths. Thirteen paths still miss the
transformed predicates. The native API regression checks the changed
predicate independently of the recorder.

[F523](properties/README.md#tied-nan-replacements-f523) checks the
equal-rank replacement of a single NaN and changed-predicate replay.
Shortening a suffix can change the acceptance decision and is outside
this scalar law.

[Python F523 reruns](properties/README.md#python-nan-tie-reruns)
distinguish tied scalar NaN replacement from strict improvement to
infinity. Thirteen paths still miss the complete law.

[F524](properties/README.md#conditional-suffix-reduction-f524) varies
the consumed Boolean suffix during canonical NaN replacement. It also
checks changed predicates and recovery after a shortened tape runs out.

[Python F524 reruns](properties/README.md#python-conditional-suffix-reruns)
match on the direct and adapted paths. Both share the same reducer.
Thirteen paths still miss the law. Forced suffixes are replay controls.
Search coverage here is limited to unforced NaN and Boolean programs.

[F525 target reservations](properties/README.md#target-reservations-f525)
separates rejected and successful target calls across clone handles on
blob replay. Initially the Python adaptation stopped at the first score
on every history. Generation is measured separately below.
After adding replay validation, each of the three F525 batches matches
48/48 histories. [Prior and current results](properties/README.md#target-reservations-f525)
also cover the scored replays in F371–372 and F389–391. These checks
do not run the optimizer.

[F526 feature collisions](properties/README.md#feature-collisions-f526)
checks target reservations and displayed events on passed, rejected
and failed callbacks. The initial adaptation matched 16/64 steps per
batch, all from replay. The 48 generation steps errored on target.

[Python target search reruns](properties/README.md#python-target-search-reruns)
match all 16 F526 subsets and eight older laws in both batches. The
original failures, intermediate replay results and current reports are
separate. The measurements cover deterministic Python callbacks.

[F527 pool restoration](properties/README.md#pool-restoration-f527)
checks exception cleanup, identity, fresh ID windows and changed
predicates. Native Python went from 40 errors to 40 exact steps in each batch.
[Paired evidence](properties/README.md#python-pool-and-machine-repair) preserves the earlier results for all nine affected laws.

[F528 strict final observations](properties/README.md#strict-final-observations-f528)
checks publication on the last replay. Native Python initially matched
64/84 steps per batch. Four abort paths leaked a case and one stable
control lost the final case under an empty phase mask.
Both batches now match 84/84 steps. Strict confirmation, quiet retries
and statistics remain separately scored.

[F99 child span regression](properties/README.md#closing-interrupted-child-spans-f99)
preserves 20 Python frontend discrepancies missed by the frozen corpus.
The repaired frontend matched both 96-program batches. The direct
worker matched the primary batch independently.

[F529 listener handoff](properties/README.md#listener-handoff-f529)
separates the observer set at capture from the set at dispatch. Native
Python initially matched 0/68 steps per batch, omitting every summary.
After repair both batches match 68/68. The linked comparison retains
each earlier report for F364, F385–388, F422–424, F467–469 and F529.
Timing lines and concurrent racing changes remain outside these histories.

[F530 append order](properties/README.md#observation-append-order-f530)
checks file visibility inside callbacks and across replay. Native Python
initially missed all 40 histories per batch because it wrote no files.
Both batches now match 40/40, including joined workers and callback
mutations. Retention and recovery after a failed append have separate
Python regressions. See the scalar repair below for the four partial wire subsets.

[F531 shrink candidate ordinals](properties/README.md#shrink-candidate-ordinals-f531)
separates cached attempts from observed executions. Native Python matched
calls and exceptions in 28/28 steps per seed. Both replay subsets matched
exactly before repair. Five search subsets lacked pass and candidate details.

[F532 signed shrink order](properties/README.md#signed-shrink-order-f532)
checks both signs at the same failing magnitude. Both Python campaigns
reproduced all 32 replay steps. Eight search steps per seed lacked
full shrink metadata before repair.

The [scalar shrink repair](properties/README.md#scalar-shrink-metadata-repair)
matches both batches for wire (44/44), ordinals (28/28) and ties (40/40).
General multi-choice metadata, changed shapes and stochastic sweeps
remain unverified by these comparisons.

[F533 mixed tuple order](properties/README.md#mixed-tuple-order-f533)
extends F513–514 across 15 workers. Ten matched both batches,
including Racket and the repaired Kotlin and Lua workers. Ada, C,
COBOL, Fortran and Pascal rejected the program throughout.

[F534 typed zero slots](properties/README.md#tuple-ties-f534) adds 120
checks to the 712 tuple replays. Ten of 15 paths matched both batches.
Ada, C, COBOL, Fortran and Pascal rejected the valid control in both
initial runs. Their errors on stale input earn no credit.

C now matches all 832 supplied checks in [the four tuple campaigns](properties/README.md#tuple-ties-f534).
Eleven of 15 paths match these batches. Ada, COBOL, Fortran and Pascal
remain unsupported. This change covers the C worker's replay path.

[F535 overflow order](properties/README.md#overflow-order-f535) extends
F517 with a rounded prefix and a remapped second field. Ten paths
matched all 168 supplied checks. Ada, C, COBOL, Fortran and Pascal
rejected valid controls in both initial batches.

[C float reruns](properties/reports/c-floats.json) match all 2,974
supplied replay checks across 13 laws, including F535, and report
240 generation errors in the shrink and midpoint campaigns. Eleven of
15 paths match all seven F535 subsets. The C public callback API
still lacks float generation and replay.

[F536](properties/README.md#subnormal-streams-f536) adds 96 generation
and 96 replay checks to F505–506. Ten paths matched both initially.
C matched only replay. Ada, COBOL, Fortran and Pascal errored on valid
controls. No extra ranking credit.

[C sampling](properties/README.md#subnormal-streams-f536) now matches
both batches of F505–506, F519 and F536. Eleven of 15 paths match these
histories. The C public callback can generate, save and replay floats
with a changed predicate. At that stage it kept the first failure. The 240 generation
errors on failure windows and the public shrink gap prompted the next checks.

[F537–538](properties/README.md#subnormal-shrinking-f537538) distinguish
a failing probe from an improvement and count accepted raw choices even
when the callback sees one value. C, Kotlin, Lua and both Python paths
now match both batches, including the 500th improvement and widened
replays. Six more paths match the supplied replays only. Ada, COBOL,
Fortran and Pascal still error on controls. Keep these subsets outside
the ranking. C also matches the 240 previously errored generation checks
and 2,974 replay checks. Public C reduction covers a single finite float
with raw magnitude below 2⁵³. Larger, nonfinite and mixed reductions
remain open.
