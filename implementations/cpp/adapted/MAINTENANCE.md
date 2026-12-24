# Maintenance

## Build the adapted headers

**Native adaptation.** This frontend retains upstream headers and shares
the from-scratch frontend’s C++ engine. Neither links to Hegel’s Rust core.

Run `sh implementations/cpp/adapted/test.sh` from the repository root.
It builds 18 selected upstream tests with a standalone harness, checks
native combinators, shrinking and replay, then builds and probes
`implementations/cpp/build/adapted-worker`.

Use the [same compiler and libraries](../README.md) with
`-Iimplementations/cpp/adapted/include`. Select one include root per
program because both frontends define the same public names.

The worker exercises boolean, weighted, integer, dependent, affine and
float programs, plus tuples of scalar generators, constants and samples. For integer bounds
outside signed or unsigned 64-bit ranges, the worker draws through
`gs::big_integers(lo,hi)`. This local extension accepts GMP `mpz_class`
values. The [dependent integer example](../examples/README.md#dependent-integers)
uses this extension for all three draws. Both C++ paths use the same underlying
reducer and encoder.
The public API also includes compose, map, flat_map, filter, one_of,
sampled_from and deferred. Reflection, full pretty printing, label reporting,
and upstream test framework integration
remain outside this subset. See [source changes and attribution](../NATIVE.md#cpp-adapted).

## Nested generators

The [nested alias property](../../../properties/README.md#nested-alias-paths)
checks that equal outputs preserve distinct choice paths. For example,
each element below is seven, but each alternative consumes different choices.

```cpp
namespace gs = hegel::generators;
auto alias = gs::one_of<int>({gs::just(7), gs::integers<int>({7, 7}),
                              gs::sampled_from(std::vector<int>{7, 7})});
auto rows = gs::vectors(gs::tuples(alias, alias), {1, 4});
```

This covers finite nesting. Recursive generators and arbitrary user-defined
failure predicates over nested values remain outside the worker protocol.

## Maps with finite keys

```cpp
namespace gs = hegel::generators;
auto flags = gs::maps(std::vector<std::string>{"a/b", "b"}, gs::booleans(), {1, 2});
```

This native overload takes a vector of distinct keys. It draws from
the remaining positions, stopping immediately when the keys run out.
An upper size limit above the number of keys is capped. Duplicate keys
and impossible lower bounds raise `std::invalid_argument`. Passing a
generator for keys keeps the existing retry behavior. The
[comparison](../../../properties/README.md#clojure-vectors-and-finite-maps)
uses string keys and Boolean values.

### Replay after changing a vector predicate

The adapted worker uses the same [ordered vector passes](../MAINTENANCE.md#ordering-vector-reductions-and-replaying-a-repaired-predicate)
as the other C++ frontend. It observes the actual call through the
adapted generator when a raised sum threshold makes a previously
failing list pass. The worker returns the passing verdict, choices and
consumed prefix. Public `hegel::test` still reports a stale failure.

## Recursive generators

`gs::recursive(leaf, branch, {.max_depth=2, .max_leaves=11})` passes
a child generator to the branch factory. Both arms must produce the
same type. The [native test](test.cpp) sums two child values and
replays a discarded first leaf. The [worker](worker.cpp) retains the
whole tree and projects each tuple to JSON without a mapping span.

## Text, binary and identifiers

The adapted handles expose `text`, `characters`, `binary`, `ip_addresses`
and `uuids`. Strings are UTF-8 and binary values are byte vectors.
The worker converts IPv6 and UUID strings to the portable hexadecimal
format. A network prefix restricts an IPv4 draw to the corresponding
integer interval. A nil UUID option adds a weighted Boolean decision.
The [unshrunk replay probes](../MAINTENANCE.md#address-replay) check the
same callback with a recorded tape and with its last field removed.

## Child streams

`TestCase::branch()` returns a callback-scoped facade over an independent
native child. It shares the [C++ engine and tests](../NATIVE.md#child-streams).
Use `auto&& child = tc.branch();` with either frontend. See the
[guide](../MAINTENANCE.md#child-streams) for the supported shrink shapes and
how to repeat the comparisons.

### Open floating-point endpoints

In a float program, `lo_open` and `hi_open` exclude their respective
bounds. Both default to false. The worker steps inward at the requested
width before deriving the minimum nonzero magnitude. This example
leaves a single value, the smallest positive binary32 subnormal.

```json
{"seed":1,"budget":1,"program":{"kind":"float","width":32,"lo":-0.0,"lo_open":true,"hi":2.802596928649634e-45,"hi_open":true}}
```

## Collections and failure replay

The shared reducer also handles vectors with three or more required
elements. The [native test](test.cpp) draws three or four integers in
0…2 and fails when their sum reaches one. It checks 58 callbacks, the
final vector `[0, 0, 1]`, replay of the oracle blob and rejection of the
stale blob after raising the threshold. See the [saved list checks](../../../properties/README.md#checking-the-saved-list-regressions).

After building, run `implementations/cpp/build/adapted-worker fixtures`
from the repository root for standalone verification. It compares full
traces and independently replays the failures. All frozen programs must run.
Unknown generators fail verification.

The [collection campaign](../../../properties/README.md#precision-in-unique-collections)
uses signed 64-bit integer elements and a wider sum. The portable worker
exercises vector and set generation, uniqueness, sum failures, filtering,
flat maps, permutations, subsequences and finite dictionaries. Local tests cover additional
public APIs including maps and arrays. The two C++ paths share their engine.

## Signed projection boundary

GCC 14.2 passed `sh test.sh` with the 18 upstream cases, corpus and
[wide replay](../test_affine_width.sh). Both manual programs passed.
Strict seating capacity and truncating shipping each aborted at the
corresponding assertion. Aborts do not produce a tape. The worker
uses a thrown failure and verifies a changed predicate. It shares the
C++ [GMP projection](../worker_codec.h) and retains native affine input
bounds. From properties run
`python residue_wide.py --worker cpp-adapted ../implementations/cpp/build/adapted-worker --out /tmp/wide.json`.

## Wide raw choices and tuple replay

With GCC 14.2.0, reran the edition 2 seating and shipping programs.
Both passed. The two mistakes, requiring strictly more seats than guests and
rounding shipping weight down, each aborted at the assertion without a
recording. The worker captures callback choices separately for replay.
`sh implementations/cpp/adapted/test.sh` passed from the repository root
including the negative control, 739 runs, 25,261 calls and 198 replays.

From properties run
`python giant_copy.py --worker cpp-adapted ../implementations/cpp/build/adapted-worker --out /tmp/cpp-adapted-copy.json`.
Repeat with `--seed 0` for singleton cancellation and a changed upper limit.
Both APIs share the C++ engine and worker codec. This extends raw affine
bounds to GMP and tests lexicographic tuple replay for Boolean and integer
leaves. Tuple failure search and general heterogeneous ordering remain open.

## Forced Boolean replacement

Reran `sh implementations/cpp/adapted/test.sh` with GCC 14.2.0 after
changing the shared replay engine. All 739 runs and 198 failure replays
passed. Both edition 2 programs (seating and shipping) passed. The
mutations, requiring strictly more seats and rounding weight down, each
aborted at its assertion. An abort produces no recording.
From properties run
`python inner_prefix.py --worker cpp-adapted ../implementations/cpp/build/adapted-worker --out /tmp/cpp-adapted-inner.json`.
Repeat with seed zero for the one-flag recording and repaired predicate.
These checks cover explicit replay. They leave general tuple shrinking open.

## Dependent filters and replay

GCC 14.2.0 passed the native test script, including 739 corpus runs,
25,261 calls and 198 replays. Seating passed. Requiring strictly more seats than guests failed at exact capacity.
Shipping passed and removing the rounding term broke the capacity
assertion. The shared test_dependent_replay.sh rejects both earlier
workers. At seed 7, budget one and bounds −1 through zero, the
even filter rejects [0, −1, −1] and accepts [−1, 0, 0].
AXicY2YAAi5GIPEfQkF5DAAQ/wEk fails at zero and passes at one.

From properties run dependent_switch.py with the worker built above
and seeds 1513101, 1513257 and 0. All 121 requests matched. The
two original dependent_history.py seeds matched 140 rows. These
tests cover filtering and final replay. Exact shrinking of dependent
failures remains unverified.

### Observing rejected dependent recordings

Manual edition 2. G++ 14.2.0 passed `sh test.sh`, tables and shipping. Strict seating
capacity and removing +999 both failed. The manual uses assert, which
aborts before recording. The worker tests use catchable failures.

From properties run `python dependent_gate.py --seed 0 --worker cpp-adapted
../implementations/cpp/build/adapted-worker --out /tmp/gate.json`. The worker reports
the rejected callback only with `observe_rejection` enabled. An incomplete
triple or stale final choice remains a replay error. The check covers
completed recordings. F342 search histories remain open.

### Wide list totals

G++ 14 passed adapted/test.sh (18 upstream cases, 739 corpus runs and 198 replays), tables and shipping. Strict seating capacity and removing +999 both aborted on assertions. The manual assertions abort before recording.

From properties run
`python list_total.py --worker cpp-adapted ../implementations/cpp/build/adapted-worker --out /tmp/total.json`.
This worker shares the standalone C++ sum predicates. General filtered failure reduction remains open.

## Binary32 overflow replay (F489, F490, F499, F501, F502)

Ran `sh test.sh` (C++20 with 18 selected upstream cases). The native test replays a negative zero ceiling,
a cancellation tie and the adjacent mantissa, then inverts the predicate.
Both README programs passed. Requiring a spare seat broke exact fits and removing the rounding term broke shipping. Built each with `c++ -std=c++20 -ffp-contract=off -Iinclude lesson.cpp -lz -lgmpxx -lgmp -o lesson` and ran `./lesson`. Both APIs share the C++ engine.

The [paired campaigns](../../../properties/README.md#rechecking-the-endpoint-repair)
matched both seeds on all 29 subsets for this path. These finite tests
cover the selected replay boundaries. They leave general shrinking open.

## Projected scalar float replay

G++ 14.2.0, manual edition 2. Seating and shipping passed. Strict seating capacity and removing the rounding adjustment each aborted at the assertion. These aborts cannot provide a failure blob.
Run `sh test.sh` here. The 18 upstream cases and 739 corpus runs passed, including 198 replays.

[Worker checks](../../../properties/README.md#replaying-generated-winners) exercise 622 scalar float replays on this
path. The worker compares the projected callback with the numeric
failure window and preserves raw choice bits. A missing threshold
keeps unconditional replay. The worker still lacks exact generation
and shrinking across F507–510. Mixed tuple comparisons remain open.

## Float tuple replay

G++ 14.2.0. Both edition 2 examples passed. The strict seating bound and removal of shipping rounding both aborted at the assertion. Aborts do not yield replay data.
Run `sh test.sh` here. 18 upstream cases, 739 corpus runs and 198 replays passed.

[Tuple comparisons](../../../properties/README.md#float-tuple-replay-repairs) cover 496 replays per tested path.
The two C++ workers share partial ordering in worker_codec.h. These checks do not establish general mixed tuple
generation or shrink parity.

## Scalar and singleton float replay

G++ 14.2.0. Both edition 2 tasks passed. The strict seating bound and removal of shipping rounding both aborted at the assertion. Aborts do not yield replay data.
Run `sh test.sh` here. 18 upstream cases, 739 corpus runs and 198 replays passed.

[Replay checks](../../../properties/README.md#scalar-and-singleton-repairs) cover 622 earlier outcomes and 336 new
steps per path. The adapted worker shares the C++ endpoint check and exact numeric ordering. The native replay test checks the incompatible tape before narrowing.
The wire protocol does not distinguish exception types on rejected
requests. Exact shrinking at the largest finite value remains open.

## Float span copies

The adapted API uses the shared C++ proposal engine.
[Both seeds](../../../properties/README.md#raw-float-span-copies) matched all 216 steps per path. The probes cover generation and replay only.
The verifier passed 739 runs, 25,261 calls, 198 replays and 18 upstream cases. Seating and Shipping passed and both prescribed changes failed. Run the corresponding worker from properties with check_float_verdict.py as shown in the linked instructions.
