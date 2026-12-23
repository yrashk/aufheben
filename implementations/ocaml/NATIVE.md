# OCaml implementation notes


**From scratch.** Aufheben independently implements part of the API provided by [hegeldev/hegel at `d5c3c738`](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/ocaml).

Local OCaml modules provide the public subset, stream, reducer and tape. Zarith provides arbitrary-precision arithmetic. Camlzip handles decompression and fallback compression.

**Source evidence.** The signature targets the original primitive API. Selected primitive examples in `native.ml` use a local exception helper. See the [Hegel license](LICENSE.hegel).

**Native entry point.** [`hegel.ml`](hegel.ml) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/f1e51b9f15b0b1a730b75421c155003b923fd226).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/ocaml.json).

**Scope.** Source locations and labels are accepted but ignored.

## Inspect the implementation

See [the maintenance notes](MAINTENANCE.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py ocaml --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.

## Short replay bodies

The [native writer](short_deflate.ml) follows the single-block encoding of
miniz_oxide 0.8.9 ([license](LICENSE.miniz)). It uses fixed codes below
48 bytes and computes dynamic codes through 8,192 bytes. Header codes stop
at seven bits. Longer bodies use the existing compressor. Exact output there
is still unverified. See the [patterned replay checks](../../properties/README.md#patterned-replay-bodies).

The [counted replay tests](native.ml) repeat 65,600 at distances
5,579 and 8,171 bytes. Both frontends check the readings and the
exact recording, exercising DEFLATE distance symbols 24 and 25.
The second recording fills the entire 8,192-byte block.

The matcher searches groups of three candidates and checks for a
longer match at the next byte through length 127. The native regression
uses 291 zero bytes in a 300-byte tape body, exercising the length-258
symbol with no extra bits. Both OCaml paths matched all 321 traces and
failure blobs in the two reports, including the reduced witness.
To repeat from `properties/` after building, run

```bash
base=../implementations/ocaml/_build/default
python report_matrix.py reports/branch-blocks-before.json reports/branch-blocks.json \
  --out /tmp/ocaml-blocks.json --worker ocaml "$base/check.exe" \
  --worker ocaml-adapted "$base/adapted/check.exe"
```

## OCaml adapted

**Native adaptation.** This frontend retains code from
[hegeldev/hegel at `d5c3c738`](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/ocaml)
under the [MIT license](adapted/LICENSE). The [entry point](adapted/hegel_adapted.ml)
uses the parent OCaml engine for generation, shrinking and replay.

Four generator templates were specialized to synchronous OCaml. Primitive
draws now use local callbacks. The typed generator representation, printer
witnesses, combinators and selected tests retain upstream source.
Run `python3 implementations/provenance.py ocaml-adapted --diff` to compare
the modules to the pinned templates. See the [build guide](adapted/README.md)
and the [separate upstream report](../../baselines/reports/ocaml.json).

## Choice spans and collection retries

The [OCaml engine](hegel.ml) tracks generator ranges in first-use order,
following the [Python generation algorithm](../python/hegel/engine.py).
Both workers compile [check.ml](check.ml) against their own frontend.
The adaptation retains the original typed `one_of` and `flat_map`
constructors. Branch selection now uses the engine's primitive index to
avoid an extra integer generator span. The adapted list representation
passes its uniqueness flag through to the engine. Position sampling
and retry-limited filters are local extensions shared by both paths.

## Repeated choices in required lists

Both frontends use [the OCaml reducer](shrink.ml). It searches the typed
choice tape for matching windows up to four choices wide, checks that
forced markers agree, then tries each distinct deletion interval in
descending order. Two different intervals may interrupt at exactly the
same prefix. The [shared tests](native.ml) check those interruptions and
the five confirmations before shrinking. The engine verifies the entire
list tape shape before selecting this reducer.

For bounded sum lists the shrinker prioritizes passes that deleted
choices, then passes that changed values, then idle passes. Ties keep
their earlier order. The worker records completed list callbacks even
when a raised threshold lets the property pass. Public reproduction
still requires a failure.

### Binary trees

Both paths use the [native OCaml tree sampler](hegel.ml). The
[adapted constructor](adapted/hegel_adapted.ml) wraps the retained
generator core with the local composite API. The worker draws the
adapted integer leaf through this wrapper. The binary constructor is
a local extension. The root span includes the target, abandoned draws
and the final retry flag.

### Counted sequences

Both paths call the [OCaml reducer](counted.ml) for the local
[counted generator](MAINTENANCE.md#counted-sequences). It evaluates the
callback on shorter prefixes, retries passing or rejected counts with
new suffixes, and revisits duplicate groups in first-occurrence order.
The [adapted constructor](adapted/hegel_adapted.ml) uses the retained
printable generator interface with an integer list renderer.

## IP addresses and UUIDs

Both frontends share [address generation](addresses.ml). The network
tables follow libhegel 0.53.8 special.rs ([MIT license](LICENSE.hegel)).
The adapted frontend retains the pinned OCaml `ip_addresses` combinator
and three tests, with local primitives, synchronous assertions and direct
printer checks. The independent frontend uses its own generator functions.
Both expose the same local IPv4 prefix and UUID extensions.

## Byte strings and scalar text

The [OCaml sampler](sized.ml) uses geometric length sampling, a
restricted scalar subset and an ordered [constant pool](string_pool.ml)
from Hegel GLOBAL_CONSTANTS_STRINGS under [MIT](LICENSE.hegel).
The adapted frontend wraps these draws in printable generator records.
The worker encodes byte strings with Base64 and emits text intervals
as scalar endpoints. The native tests verify surrogate exclusion,
combining marks, immutable observations and empty alphabets.

Standalone replay decodes bytes directly and text as little-endian
Unicode scalar values. The engine checks lengths and alphabet membership
before exposing a recorded value to the property.

## Floating point

The [OCaml sampler](floats.ml) implements the same 17 mixture components
as the [Python](../python/hegel/floats.py) and [Rust](../rust/src/floats.rs)
ports. Both OCaml frontends use the weights initialized on stream creation.
The adaptation exposes the sampler through a printable generator. The
[codec](tape.ml) reads and writes tag 2 as eight little-endian bytes,
preserving NaN payloads and signed zero before width conversion.

The [shared suite](native.ml) adds five float examples from the pinned
OCaml primitive tests under [MIT](LICENSE.hegel), using local assertion
helpers. Separate tests cover excluded endpoints, overflow projection,
a changed predicate and a bound that rejects the recorded choice.

## Child streams

`Hegel.clone` is a local extension inherited by the adaptation.
The [stream](stream.ml) takes four consecutive words from its parent
and inherits the parent's sampling weights. The [runner](hegel.ml)
retains live children in creation order and closes all of them when
the callback returns. Recursive choice encoding uses the existing
[OCaml tape codec](tape.ml). Only the [worker](check.ml) translates
the native span names to the pinned generator and primitive IDs.

The [clone reducer](clone_shrink.ml) follows the passes exercised by
the [Nim implementation](../nim/src/hegel/clone_shrink.nim), using
Zarith for signed distances and the local [integer search](shrink.ml).
It caches completed probes and replays incomplete deletions to preserve
interrupted events. The [native suite](native.ml) exercises both
frontends, checking sibling order, stale predicates, child lifetimes,
unstable consumption, exact attempt counts and independent blob replay.

## Boolean copy proposals

Both workers give plain and weighted Booleans the same generator label,
including inside nested tuples. This lets the scheduler group structurally
equivalent spans before checking individual probabilities. The
[regression test](product_test.ml) compares the first mutation at callback
11 for two sibling tuples containing a plain flag and a weighted fair flag.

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
use the sum of the consumed readings. The [native checks](native.ml)
exercise replay with a sum predicate.
