# C++ implementation notes


**From scratch.** Aufheben independently implements part of the API provided by [hegeldev/hegel at `d5c3c738`](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/cpp).

The header implements the public generator subset directly. Integer sampling and reduction use local headers and GMP. No linked Hegel library is needed.

**Source evidence.** Compare the pinned include tree with `include/hegel/`. API names follow the frontend. The local check program exercises callbacks and replay. See the [Hegel license](LICENSE.hegel).

**Native entry point.** [`include/hegel/hegel.h`](include/hegel/hegel.h) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/a8d9b4b5741b0c4469b1ba06c460eb9bd5fc2296).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/cpp.json).

**Scope.** The upstream type-erased generator interface and full test suite remain open.

Both C++ frontends use the [vector reducer](include/hegel/vector_shrink.h).
Its repeated-window deletion pass follows `delete_between_repeats` in
libhegel 0.53.8 (`libhegel/src/native/shrinker/deletion.rs`). The
alternating tape positions distinguish integers from continuation flags.
A matching window must also agree on which flags are forced. Only
identical cuts are deduplicated, so distinct interrupted attempts remain
observable even if they consume the same prefix.

## Inspect the implementation

See [the maintenance notes](MAINTENANCE.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py cpp --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.

<a id="cpp-adapted"></a>
## C++ adapted

The [scalar float replay comparison](../../properties/README.md#replaying-generated-winners) uses the adapted frontend’s native
draw and tape reader. It covers ordered windows, cancellation, signed
zeros and unordered NaNs. Only the oracle produced the search winners.


**Native adaptation.** [Upstream frontend at d3a78cb7](https://github.com/hegeldev/hegel/tree/d3a78cb7d2339888c7e6e9fd1d6ce68dbf784ccf/frontends/cpp)
· [native header](adapted/include/hegel/hegel.h) · [build and tests](adapted/README.md)
· [MIT license](LICENSE.hegel). The [separate upstream test results](../../baselines/reports/cpp.json) cover an older revision of the unmodified binding.

Five headers are verbatim (config, repr, primitives, numeric and temporal types).
The generator part of core.h retains upstream type erasure and uses scoped
native spans for retries. Combinators stop after deferred. The boolean
implementation moves from src/generators.cpp into the umbrella header.
Local TestCase, printing and internal draw functions replace the C ABI.
Both frontends share the native C++ engine and trace codec, so agreement
between them provides no independent check of the engine.

Run `python -S implementations/provenance.py cpp-adapted --diff` from the
repository root to compare each retained header to the pinned archive.
The standalone tests adapt bodies from upstream tests/test_generators_numeric.cpp
and tests/test_generators_combinators.cpp.

## Short replay blocks

The adapted umbrella header adds a local GMP generator alongside the upstream numeric templates. Both C++ frontends use the same encoder.

The native encoder follows [miniz_oxide 0.8.9](LICENSE.miniz) for
single-block replay bodies up to 8,192 bytes. Header codes use at most seven bits.
Longer tapes fall back to zlib and may differ in compressed bytes.

The [counted replay tests](test_counted.h) repeat 65,600 at distances
5,579 and 8,171 bytes. Both frontends check the readings and the
exact recording, exercising DEFLATE distance symbols 24 and 25.
The second recording fills the entire 8,192-byte block.

The matcher follows hash chains in groups of three. It limits the search
to 43 groups for short matches and 11 when extending 32 or more bytes.
At 128 bytes it takes the current match without checking the next offset.
A 300-byte integer tape tests the special length-258 symbol.

## Collection adaptation

The [collection header](adapted/include/hegel/generators/collections.h)
comes from the same MIT-licensed `d3a78cb7` pin as the other adapted headers
([notice](adapted/LICENSE)). The one added line calls `finish_vector` to
register ordinary vector bounds for reduction. The local
[CollectionHandle](adapted/include/hegel/internal.h) tracks accepted
elements and rejected duplicates. Both C++ frontends call the same
[continuation and stopping logic](include/hegel/hegel.h).

Six additional cases adapted from upstream
`tests/test_generators_collections.cpp` exercise array composition,
invalid sizes and uniqueness by key. They use the local assertion harness
and seeded settings. The upstream source and the Rust-backed baseline
remain unchanged.

## Nested generator programs

The [adapted worker](adapted/worker.cpp) compiles nested sequences and
branches into `vectors` and `one_of` over `AnyGenerator` handles.
It projects typed values into JSON while preserving generator labels.
A conversion through an extra `map` would add a span to the trace.
Wire tuples have runtime arity, so the worker combines their labels in
member order and draws each member through its handle. The public
[test](adapted/test.cpp) also exercises statically typed tuples.

## Finite key maps

The adapted [facade](adapted/include/hegel/hegel.h) adds an overload
of `maps` taking a vector of distinct keys and a value generator.
It samples remaining positions and draws each value before the next key.
The [upstream generator overload](adapted/include/hegel/generators/collections.h)
still rejects duplicate draws. The finite overload uses the existing
native collection handle, index draw and generator labels.

## Vector pass order and replay

The [shared C++ reducer](include/hegel/vector_shrink.h) follows the
progress ordering in the [native Python reducer](../python/hegel/shrink.py).
It schedules structural and numeric passes locally. Both [the standalone
worker](check.cpp) and [the adapted worker](adapted/worker.cpp) capture
list replay data inside the callback, leaving the public reproduction
contract unchanged. The [worker regression](test_list_replay.sh) runs
against both paths. The workers share [sum predicates](worker_codec.h)
that compare an exact sum with decimal thresholds and apply divisibility
before the assertion. An interrupted draw cannot count as a filtered list.

### Recursive generators

The [local recursive adapter](adapted/include/hegel/generators/recursive.h)
passes adapted handles to the shared C++ tree generator. The adapted
tuple generator draws the two child handles. Its JSON conversion must
preserve the original tuple span. An additional map changed later
mutations in [12 of 48 histories](../../properties/reports/cpp-tree-map-before.json).

### Value generators

The [value handles](adapted/include/hegel/generators/values.h) are local
C++ additions. Each implements the adapted generator interface and draws
through the same native sampler as the standalone frontend. The worker
uses these handles for character filters, text, bytes, IP addresses and
UUIDs. The verifier now checks every frozen run without a skip list.

### Tagged leaves in recursive trees

The [adapted worker](adapted/worker.cpp) creates the JSON array for a
pair explicitly. Automatic conversion of two tagged integer leaves
can construct an object and discard a duplicate key. The regression
uses the signed 64-bit minimum in both positions. It keeps the upstream
tuple label and introduces no map span. See the [reduced witness](../../properties/reports/cpp-tree-integers-before.json).

### Counted sequences

The shared [counted reducer](include/hegel/counted_shrink.h) invokes the
property on shorter prefixes to find the first failing count. Passing
prefixes get independent continuation streams. Repeated values are
tried in first-occurrence order, and incomplete probes retain the
choices they consumed. Each frontend exposes the operation on its own
`TestCase`. The [worker codec](worker_codec.h) evaluates count filters
and thresholds only after drawing the complete suffix. See the
[supported scope](MAINTENANCE.md#counted-sequences).

## Child streams

`TestCase::branch()` is an Aufheben extension shared with the adapted
frontend. The parent takes four words for each new child and copies its
sampling weights. [The runner](include/hegel/hegel.h) retains children in
creation order. Each replay cursor advances independently. The
[tape writer](include/hegel/shrink.h) serializes a child only after the
callback, so later draws on an earlier sibling are included.

A chain ending in a single integer reuses the scalar reducer. At each
depth it retries deletion of the child and its contents, tracking the
interrupted prefixes separately from cached scalar candidates. The
[shared tests](test_streams.h) check 118 callbacks for a two-level
failure, explicit reproduction, a changed predicate and a parent mutation.
The worker projects the pinned Python span IDs for primitive and public
draws. Those IDs apply only to portable observations.

A mixed parent schedule must register both the primitive and generator
groups before choosing mutation candidates. With seed 1 and a budget of
20, create a child, draw Boolean, integer and Boolean on the parent,
then an integer on the child. Both integer ranges are 0 through 100.
On callback 11 the oracle and the adapted API produced
`[true, 51, true, 15]`. The independent API previously returned
`[true, 40, true, 11]` because it skipped the first Boolean label
before opening any integer spans. The shared test now checks the full
draw order on both APIs.

The [two-choice reducer](include/hegel/branch_shrink.h) follows the
[Java pair search](../java/src/main/java/dev/hegel/BranchPairShrink.java)
and [Go sibling search](../go/clone_siblings.go). In a single leaf it
compares signed distances from the simplest value, coordinating both
draws when a transfer or reordering can simplify the first. Across
siblings it runs scalar passes against a cache keyed by both values in
creation order. Every partial trial re-enters the property, preserving
the choices actually consumed before interruption. The shared
[worker](worker_codec.h) uses the child cursor to distinguish a completed
draw from an empty span. See [limits and checks](MAINTENANCE.md#two-integer-draws).

### Replay a total

Both frontends obtain the readings from their own `draw_counted`
method. [The shared predicate](worker_codec.h) totals these values
in a wide accumulator. The leading count appears only in the output
tape. Run [the replay tests](test_list_replay.sh) with either worker
to check rejection and a raised threshold.
The [`counted-sum` example](MAINTENANCE.md#which-readings-enter-the-total)
shows how to change the predicate on a saved packet.

### Generate packet totals

Both workers set `Settings::shrink_counted` to `false` for the
[shared native runner](include/hegel/hegel.h). The property receives
four unreported confirmations and a final call using the original
choices. Run [the replay script](test_list_replay.sh) with
`build/check` or `build/adapted-worker` to exercise both paths.

For `shrink: false`, use a nonnegative `fail_at`, `lo = 0`,
`hi` from 1 through 10 and a budget from 1 through 24. Optional
`multiple_of` filters totals before testing the inclusive failure window.

With `shrink: true` and `fail_at = 0`, the empty packet always fails. After five confirmations, the counted reducer
checks each complete proposal against the sum and reports interrupted
proposals before filtering. The maximum count may reach 65 for budgets
above one. A single random case supports maxima through 10.

### Keep one unit

[The shared counted reducer](include/hegel/counted_shrink.h) also supports
`fail_at = 1` when `hi` is 1 through 10, no filter excludes one and
the first failing packet starts with a positive reading. When that
reading exceeds one, the reducer tries it twice as a count without
drawing a suffix, unless it equals the initial count. It then accepts
`[1,1]` and sweeps twice, skipping cached singletons. A leading one
needs only one sweep. Other positive minima remain unsupported.

## Wide affine results

Both worker frontends use [worker_codec.h](worker_codec.h) to map native
integer generators to GMP integers. The generator performs the draw through
the selected API and materializes the mapped value before returning.
The callback compares that value with the failure limits. The recording
retains the underlying integer. The two frontends share the C++ engine.
Both workers now select unsigned or GMP generators when a signed 64-bit
generator cannot represent the raw interval. The [copy law](../../properties/giant_copy.py)
checks nested projections, forced flags and lexicographic replay windows.
The raw tape survives changes to the predicate. Chained maps and tuple
failure search remain outside that check.

The standalone scalar worker now validates positive filter divisors
with the GMP parser used during evaluation. The adapted worker already
accepted these large divisors. Both paths share the C++ engine.

Both C++ APIs use the same Boolean replay engine. Forced probability
endpoints replace one slot even when the tape held an integer or ended
there. Ordinary draws still require the recorded type. The
[nested prefix checks](../../properties/inner_prefix.py) compare the
resulting choices and consumed recording through both workers.

Both workers now use [worker_codec.h](worker_codec.h) for dependent
integer draws. Each uses its own frontend to draw the endpoints and
the integer between them. The third value controls rejection and replay.
The common C++ engine still owns the schedule and recording.

[Dependent replay](../../properties/dependent_gate.py) checks parity
and divisibility on the third choice before the assertion. With
`observe_rejection: true` a rejected callback returns the consumed
prefix and all three choice nodes. Ordinary failure replay still
reports an error on rejection.

### Binary32 overflow

Round the scaled interval before adding the floor. Restore the signed
endpoint on equality before narrowing. The tape retains the binary64
choice. See the [paired replay evidence](../../properties/README.md#rechecking-the-endpoint-repair)
and [native regression](MAINTENANCE.md). Both C++ frontends use this code.

The [float tuple replay checks](../../properties/README.md#float-tuple-replay-repairs) exercise numeric and Boolean
leaves, including reached and skipped NaNs. The two C++ workers share partial ordering in worker_codec.h.

[Scalar and singleton replay](../../properties/README.md#scalar-and-singleton-repairs) checks endpoint precision
and numeric windows at finite maxima. The standalone worker validates the float generator separately from its predicate. Both C++ paths use the same GMP comparison and endpoint validation. The C++ callback test verifies the raw choice before narrowing.

## Float span copies

The shared proposal engine now checks float constraints and caches raw tapes, including tapes without integer or Boolean slots.
[Both seeds](../../properties/README.md#raw-float-span-copies) matched all 216 steps per path. The probes cover generation and replay only.
