# Haskell implementation notes


**Native adaptation.** This frontend retains code from [MercuryTechnologies/zizek at `603eec1c`](https://github.com/MercuryTechnologies/zizek/tree/603eec1c70f4f6e1e445cdf0847c6723fd63997e) and uses a native engine.

The Zizek API subset uses local Haskell generation, search and replay. The Cabal package drops the Hegel C dependency.

**Source evidence.** `src/Hegel/Seed.hs`, `src/Hegel/Replay.hs`, `src/Hegel/Internal/Replay.hs` and `test/BasicProperties.hs` match the original library and unit tests. Preserve MPL-2.0 obligations on covered files. See the [license](LICENSE) and [engine notice](LICENSE.hegel).

**Native entry point.** [`src/Hegel/Internal.hs`](src/Hegel/Internal.hs) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/875301b47a23fd1ae8618e55bd34fa891c3544a8).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/haskell.json).

**Scope.** The test support module adapts only the supported report subset.

## Inspect the implementation

See [the maintenance notes](MAINTENANCE.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py haskell --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.

## Short replay bodies

The [native writer](src/Hegel/ShortDeflate.hs) follows the single-block encoding of
miniz_oxide 0.8.9 ([license](LICENSE.miniz)). It uses fixed codes below
48 bytes and computes dynamic codes through 8,192 bytes. Three-byte hash
chains and bounded lazy matching follow the pinned level-six search.
A header code may use at most seven bits. If a Huffman tree would need
eight, the writer reassigns lengths by frequency and symbol. The
[31-item regression](test/Spec.hs) checks the resulting bytes.
Bodies over 8,192 bytes still use the existing compressor and may differ. See the [patterned replay checks](../../properties/README.md#patterned-replay-bodies).

## Distinct collections

The native [generators](src/Hegel/Gen.hs) extend the local list API with
`uniqueList` and `set`. Both track accepted elements using `Data.Set` and
keep duplicate attempts on the tape. The [runner](src/Hegel/Runner.hs)
counts generation interruptions toward the invalid budget and remembers
interrupted tapes during mutation, following the
[native Python engine](../python/hegel/engine.py). The adapter normalizes
sets to sorted wire values after generation.

## Sampling positions and filtering

The [generator module](src/Hegel/Gen.hs) implements the position sampling
algorithm in the pinned Python frontend's `hegel/generators/collections.py`.
It uses `Data.Sequence` to delete each selected position. The adapter
composes dependent generators using the Haskell `Gen` monad. Each filter
attempt has a separate mutation span. A new regression checks callbacks
44 and 45 from [F155](https://yrashk.com/aufheben/findings.html#F155).

## Fixed pair reduction

The [Haskell reducer](src/Hegel/Shrink.hs) follows the search schedule of
the [Zig pair reducer](../zig/src/shrink.zig) using arbitrary-precision
integers and the native scalar minimizer. The runner registers ordinary
list bounds and requires the list to occupy the entire tape. Failed
prefix replays still reach the observer. Only complete pairs enter the
outcome cache.

## Variable list reduction

The [list reducer](src/Hegel/ListShrink.hs) shares integer simplification
and ordered search with the scalar and pair reducers. Its variable list
passes follow the [native Clojure engine](../clojure/src/aufheben/shrink.clj).
For repeating windows, Haskell follows the pinned Rust shrinker's
`delete_between_repeats` in `libhegel/src/native/shrinker/deletion.rs`.
Matching windows must agree in node type, value and forced flags.
Extension probes use a child of the generation stream. Explicit replay
continues to require a compatible choice prefix.

The variable list scheduler follows the [Python port](../python/hegel/shrink.py).
Each sweep records whether a pass shortened the list, improved its values
or made no progress. A stable sort puts deletions first and idle passes
last. Sum-preserving transfers and joint lowering have separate priorities.
Fixed pairs use their own reducer because their tapes omit continuation flags.

### Binary trees

The local [binaryTree combinator](src/Hegel/Gen.hs) uses the existing
generator monad. The [stream](src/Hegel/Stream.hs) provides a separate
uniform 64-bit target draw. The worker and [native tests](test/Spec.hs)
exercise the same public combinator with different result types.

### Counted draws

The [generator](src/Hegel/Gen.hs) draws a count and one integer per
element using the existing Haskell sampler. The [runner](src/Hegel/Runner.hs)
selects a [counted reducer](src/Hegel/Counted.hs) when the collection
occupies the whole tape. It follows the pass order of the independent
[Rust port](../rust/src/counted.rs). Shorter counts run the original
property to discover which count fails. Continuations draw from fresh
child streams. The worker retains partially consumed prefixes when
a probe overruns and only reports a passing replay for a completed
callback. See [coverage and limits](MAINTENANCE.md#counted-integer-draws).

### IP addresses and UUIDs

The [special-purpose network tables](src/Hegel/Networks.hs) follow
libhegel's `special.rs` via [the TypeScript port](../typescript/src/addresses.ts),
under the [Hegel MIT notice](LICENSE.hegel). The [Haskell generators](src/Hegel/Gen.hs)
use local integer choices and preserve their original values on the tape.
A network address or UUID occupies one generator span. Its component
octets or words cannot be copied as independent draws. The [worker](test/Main.hs)
formats the generated numbers for the portable protocol.

### Sized draws

[Hegel.Sized](src/Hegel/Sized.hs) adds typed ByteString, Text and Char
generators to the local Gen interface. Each nonempty domain records
one choice with inclusive lengths and, for text, ordered disjoint
scalar intervals. The edge pool follows Hegel GLOBAL_CONSTANTS_STRINGS
under [MIT](LICENSE.hegel). [Tape](src/Hegel/Tape.hs) stores the raw
byte payload or scalar count and UTF-32LE data. The verifier alone
uses the portable JSON representation.
The [replay test](test/Spec.hs) combines raw bytes with a supplementary
scalar, checks the exact nodes and changes the predicate to confirm the
failure disappears.

## Floating-point generators

[FloatProperties.hs](test/FloatProperties.hs) contains the two unchanged
float and double test groups from Zizek's
[StandardGenerators.hs](https://github.com/MercuryTechnologies/zizek/blob/603eec1c70f4f6e1e445cdf0847c6723fd63997e/tests/unit/StandardGenerators.hs#L67-L123).
The module name and imports were narrowed to these tests. The source
remains under the [MPL-2.0](LICENSE). The builder implementation in
[Gen.hs](src/Hegel/Gen.hs) uses the local
[IEEE sampler](src/Hegel/Floats.hs). Both widths record a binary64 choice
before converting to the public return type.

## Child streams

`H.clone` and `H.inChild` extend the adapted API. The local
[stream generator](src/Hegel/Stream.hs) advances the parent by four words
and carries its mixture weights into each child. The
[callback context](src/Hegel/Internal.hs) shares a journal across the
tree and freezes the choices in creation order at callback exit. Each
child keeps its own tape position and integer and boolean span offsets,
including an empty span on interruption.

[Child shrinking](src/Hegel/CloneShrink.hs) reuses the native integer
passes and runs deletion probes, sibling descent and two-field reduction
against the full property. Replay uses the existing recursive tag 5
codec. The [local tests](test/Spec.hs) check interleaving, nested replay,
changed predicates and handle lifetime. No upstream Zizek source files
were imported for these additions.

## Boolean product labels

The [portable runner](test/Main.hs) computes a structural label recursively.
Fair and weighted Boolean leaves use the same public generator and now
give enclosing tuples the same label. A proposed copy still checks the
leading probabilities. Splitting the labels made 60 of 96 block histories
differ even when the original leaf draws matched. After normalization the
worker matched all 96 block histories and 384 plain, forced, fair and
weighted stream and copy histories with libhegel 0.53.8.

## Generate by total

The [meter example](examples/README.md#why-does-sharing-the-limit-change-the-result)
uses `counted-sum` with explicit `shrink: false`, `lo: 0`, a maximum
from 1 through 10 and a budget from 1 through 24. Supply `fail_at` and
optionally `fail_through` for an inclusive window. The `multiple_of`
filter checks the sum before applying that window. The first failure
gets four unreported confirmations and a final observation with the
original choices.

With `shrink: true` and `fail_at: 0`, the worker accepts maxima from
0 through 65. The [empty packet](examples/README.md#when-does-an-empty-packet-fail)
remains a failure. Five confirmations precede shrinking. Each complete
attempt checks the sum again. Incomplete packets report an interruption.

For [one positive reading](MAINTENANCE.md#why-keep-one-reading), use
`fail_at: 1`, no filter and a maximum from 1 through 10. The first
failing packet must start with a positive reading. If it exceeds 1,
the search lowers it to 1 and tries longer packets in two rounds.
Removing the count also produces two interrupted probes unless the
first reading equals the original count. Each complete packet rechecks
`fail_through`. A leading zero and higher failure thresholds remain
unsupported for positive-sum shrinking.

## Replay by total

The [total example](MAINTENANCE.md#does-the-count-belong-in-the-total) uses
`counted-sum` to replay a saved packet. The count still controls the number of
readings and any shared bound. Filters and inclusive failure thresholds
use the sum of the consumed readings. The [native checks](test/Spec.hs)
exercise replay with a sum predicate.
