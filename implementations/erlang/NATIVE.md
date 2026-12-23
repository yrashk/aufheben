# Erlang implementation notes


**Native adaptation.** This frontend retains code from [ghuntley/hegel-erlang at `44b4c8e1`](https://github.com/ghuntley/hegel-erlang/tree/44b4c8e109313f14733b06f2025e64f3c65a0bc9) and uses a native engine.

The facade and generator combinators were adapted to call OTP code for sampling, search and replay.

**Source evidence.** `include/hegel.hrl` and `test/hegel_tests.erl` are identical. Compare `src/hegel.erl` and `src/hegel_gen.erl` to see the changed call sites. See the [license](LICENSE.hegel-erlang) and [engine notice](LICENSE.hegel).

**Native entry point.** [`src/hegel.erl`](src/hegel.erl) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/2851404e2a09530c99facbfb51aa117de56e7ad2).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/erlang.json).

**Scope.** Float and event APIs remain incomplete.

## Inspect the implementation

See [the maintenance notes](MAINTENANCE.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py erlang --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.

## Short replay bodies

The [native writer](src/hegel_short_deflate.erl) follows the single-block encoding of
miniz_oxide 0.8.9 ([license](LICENSE.miniz)). It uses fixed codes below
48 bytes and computes dynamic codes through 8,192 bytes. The three-byte
hash chain limits probes in groups of three and checks for a longer
match one byte ahead for lengths below 128. Native tests check exact
bytes for a 258-byte match and a 4,050-byte backward match. Another test
stores one integer in a 1,025-byte body. On this input the old zlib fallback
decoded to the same integer but wrote different bytes from Rust (F262).

The [long recording tests](test/scalar_tests.erl) repeat a sequence
of 12 readings after 4,896 and 7,296 bytes. Both bodies are exactly
8,192 bytes long. These examples check DEFLATE distance codes 24 and 25
against the pinned writer and decode both results.

A signed list from seed 713414 exposed a difference even though the decoded
values agreed. Its header needed an eight-bit code where DEFLATE permits
only seven. The writer now redistributes code lengths and breaks frequency
ties by symbol. A native test checks the exact recording for a reduced
31-item list. Bodies above 8,192 bytes still use zlib and may differ. See the [patterned replay checks](../../properties/README.md#patterned-replay-bodies).

## Tuple mutation

The generator wrappers record the start and end of each draw. The engine
groups repeated labels by entry order, including empty spans for constants.
The stream copies complete spans when the constraints on their first choices agree. The native
`sampled_from/1` extension and tuple tests are local additions. The upstream
header and six upstream tests remain unchanged.

## Bounded lists

The adapted list generator now draws a continuation before each element
and at termination for variable sizes. Fixed-size lists skip length draws.
The OTP engine validates forced continuation markers on explicit replay.

The local [list reducer](src/hegel_list_shrink.erl) follows the stable
pass ordering in libhegel 0.53.8, `src/native/shrinker/scheduling.rs`.
Each sweep promotes passes that shortened the tape, followed by those
that improved values. Ties retain the preceding order. Sum-preserving
transfers and joint lowering compete separately. Each run owns its
candidate cache and random stream. The worker requires a list threshold
on replay and reports the consumed tape even when the threshold now passes.

## Structural generation and retries

The [stream](src/hegel_stream.erl) copies complete generator ranges and
the [runner](src/hegel.erl) repairs stale mutation choices while keeping
explicit replay strict. Generator labels reflect nested element types and
ordering. The [generators](src/hegel_gen.erl) use the portable zero-based
branch index and three-attempt filter limit. This changes the earlier local
one-based branch tapes and 100-attempt rejection behavior.

`unique/3`, `permutation/1`, `subsequence/3` and `dict/4` are native
extensions. The algorithms follow the [Python engine](../python/hegel/engine.py).
The [worker](test/aufheben_check.erl) uses `bind/2` for dependent flag
lists and normalizes sets after the draw. Tests include shortened replay
tapes, distinct attempts, repeated positions and a changed predicate.

## Binary trees

The [binary tree extension](src/hegel_tree.erl) uses the branching
probabilities from the [Python engine](../python/hegel/recursion.py),
specialized to an arity of two as in the [Rust port](../rust/src/tree.rs).
The [generator](src/hegel_gen.erl) gives the root and its subtrees a
shared mutation label. Pair construction and leaf draws have separate
labels. Abandoned attempts retain their spans and choices. On the ninth
unsuccessful attempt the engine interrupts the draw.

The [stream](src/hegel_stream.erl) samples a uniform leaf target from
a full 64-bit word. The [runner](src/hegel.erl) records the retry decision
without consuming a random word. During generation, an invalid copied
target is repaired within the new bounds. Explicit replay rejects it.

## Count-prefixed draws

`hegel:draw_counted/3` is a local extension. Each call records the count
and all elements as ordinary integer draws. The [reducer](src/hegel_counted.erl)
uses the counted search order from [Aufheben's Python implementation](../python/hegel/counted.py).
The Erlang callbacks decide which shorter counts reproduce the same failure.
The reducer reserves a child stream for each continuation, retains completed
and interrupted probes, and restores process-local state on exit. The
[worker](test/aufheben_check.erl) checks changed predicates by observing a
completed replay. Public `hegel:reproduce/3` retains its stale-failure exception.

The new hegel_gen IP and UUID functions call [hegel_addresses](src/hegel_addresses.erl)
and rely on local raw choice variants in hegel.erl. These keep the
choice nodes visible without copying individual fields during mutation.
The ordered network constants follow Hegel's MIT-licensed special.rs via
the [Aufheben Rust port](../rust/src/addresses.rs). Address tuples and
byte binaries stay native until the comparison worker formats them.

[hegel_sized](src/hegel_sized.erl) implements byte and scalar choices
in Erlang. The ordered constant strings follow the MIT-licensed Hegel
pool (see [license](LICENSE.hegel)). Generator outputs are binaries.
The worker Base64-encodes arbitrary byte choices and preserves UTF-8 text.

The [tape codec](src/hegel_tape.erl) keeps the type tag when converting
choice nodes to replay inputs. Both kinds produce binaries in the public
API. Tag 3 stores raw bytes and tag 4 stores little-endian UTF-32 scalar
values. Even a byte sequence containing valid UTF-8 cannot satisfy a
text draw on replay.

The upstream `float/0` and `float/2` constructors now draw through
[hegel_floats](src/hegel_floats.erl). The native `float/3` extension
exposes the portable widths and unbounded replay. Non-finite choices
retain their binary64 bits in tagged tuples.

### Cloned streams

`hegel:clone/1` is a local extension. The [child streams](src/hegel_clones.erl)
follow the [Go implementation](../go/clones.go) and
[scalar descent](../go/clone_scalar.go). The parent consumes four words
per child and the child inherits both distribution mixtures. A child
holds a separate cursor until the callback returns. The root records
public draws in execution order and stores clone choices in creation
order with child-local span indices. Cleanup drops each process-local
cursor, including descendants created during an interrupted callback.

The [codec](src/hegel_tape.erl) now writes nested tag 5 records and
retains empty child tapes. The limited scalar shrinker caches completed
probes and executes interrupted deletions on every pass. Labels in the
worker match the pinned Python integer and Boolean generators.

[Pair reduction](src/hegel_clone_pair.erl) follows the local
[Java passes](../java/src/main/java/dev/hegel/BranchPairShrink.java)
and [Go ordering](../go/clone_pair.go). Distances are Erlang integers,
including for negative or displaced bounds. A child with two draws
can exchange values and transfer part of the sum between positions.
The [sibling reducer](src/hegel_clones.erl) follows the
[Java sibling schedule](../java/src/main/java/dev/hegel/SiblingShrink.java).
It shrinks one child at a time, reuses results keyed by both children,
and preserves the property's draw order on interrupted tapes.

## Counted sums on replay

The worker uses the [native counted draw](examples/README.md#sum-the-two-prices)
and adds the consumed readings with exact integer arithmetic. The
`counted-sum` replay program applies the divisor and inclusive failure
interval to this total. It preserves the count and drops the spare
choices when writing the new recording. Filtered totals return an
error.

To [keep the first failure](examples/README.md#keep-the-first-failing-total), set
`shrink: false`, `lo = 0`, `hi` from 1 through 10 and a budget from 1
through 24. The first failing total triggers four confirmations and
a final replay of the same choices.

[Empty basket shrinking](examples/README.md#shrink-to-an-empty-basket) requires
`shrink: true`, `lo = 0`, `fail_at = 0` and an interval that includes
zero. With budgets 2 through 33, `hi` can range from 0 to 65. With
one random draw, the upper limit is 10.

[One retained price](examples/README.md#keep-one-price) covers `shrink: true`,
`fail_at = 1`, `lo = 0` and `hi` from 1 through 10. The first failing
packet must start with a positive price, and one must fail on its own.
[Lowering a larger price](examples/README.md#lower-the-first-price) restarts
the count probes with that price reduced to one. Deleting the original
count gives two interrupted reads unless it equals the first price.
A zero first price and higher failure thresholds remain unsupported.
