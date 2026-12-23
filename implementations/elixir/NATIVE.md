# Elixir implementation notes


**From scratch.** Aufheben independently implements part of the API provided by [mvkvc/hegel-elixir at `82706da4`](https://github.com/mvkvc/hegel-elixir/tree/82706da487e508097b87bebd283b0daf02149ecb).

The BEAM runner keeps active case state in the process dictionary. The generator, stream, reducer and tape modules run locally.

**Source evidence.** The shared test helper is identical. `upstream.sh` fetches selected test bodies for comparison. Weighted Boolean draws extend the API. See the [license](LICENSE.hegel-elixir) and [engine notice](LICENSE.hegel).

**Native entry point.** [`lib/hegel.ex`](lib/hegel.ex) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/8da12d3ca50f36a319562d2f32c2b9157599c36e).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/elixir.json).

**Scope.** Only selected settings and failure paths are implemented.

## Inspect the implementation

See [the maintenance notes](MAINTENANCE.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py elixir --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.

## Short replay bodies

The [native writer](lib/hegel/short_deflate.ex) follows the single-block encoding of
miniz_oxide 0.8.9 ([license](LICENSE.miniz)). It uses fixed codes below
48 bytes and computes dynamic codes through 8,192 bytes. The three-byte
hash chain limits probes in groups of three and checks for a longer
match one byte ahead for lengths below 128. Native tests check exact
bytes for a 258-byte match and a 4,050-byte backward match. Another test
stores one integer in a 1,025-byte body. On this input the old zlib fallback
decoded to the same integer but wrote different bytes from Rust (F262).

The [long recording tests](test/native_test.exs) repeat a sequence
of 12 readings after 4,896 and 7,296 bytes. Both bodies are exactly
8,192 bytes long. These examples check DEFLATE distance codes 24 and 25
against the pinned writer and decode both results.

A signed list from seed 713414 exposed a difference even though the decoded
values agreed. Its header needed an eight-bit code where DEFLATE permits
only seven. The writer now redistributes code lengths and breaks frequency
ties by symbol. A native test checks the exact recording for a reduced
31-item list. Bodies above 8,192 bytes still use zlib and may differ. See the [patterned replay checks](../../properties/README.md#patterned-replay-bodies).

## Variable-length lists

The local [list reducer](lib/hegel/list_shrink.ex) follows the OCaml search order.
It operates on both logical elements and the alternating continuation
and integer tape. Each run owns its candidate cache and random stream.

## Elixir adapted

**Native adaptation.** This frontend retains code from
[mvkvc/hegel-elixir at `82706da4`](https://github.com/mvkvc/hegel-elixir/tree/82706da487e508097b87bebd283b0daf02149ecb).
See the [MIT license](adapted/LICENSE).

The [adapted generator modules](adapted/lib/hegel/generators.ex) keep
the upstream schema parser, integer validation, mapping, alternatives,
tuple and sampling constructors. The local test case interprets the
schemas. We added weighted booleans, bounded lists and choice labels.
The two Mix projects compile the same Elixir runner, random stream,
reducer and replay code. Each compiles only its own generator modules.

The [selected upstream tests](adapted/test/generators_test.exs) exercise
both schema parsing and callbacks. Run
`python3 implementations/provenance.py elixir-adapted --diff` from the repository root.
The [unmodified binding](../../baselines/reports/elixir.json) has its own comparison.

Both Elixir frontends delegate list continuation and replay to
`Hegel.TestCase` and use their own generator callbacks for each element.

Both frontends share the [list reducer](lib/hegel/list_shrink.ex) for
variable-length integer lists. The search tracks interrupted deletions
and coordinated element changes in each isolated run.

In e3cf6f6 both frontends record span boundaries, including empty spans.
Mutation can copy compatible spans by generator shape and generate a fresh
suffix. Explicit replay still enforces the requested bounds. The adaptation
keeps schema dispatch for basic elements and falls back to native callbacks
for compound tuples and alternatives. The shared [collection helpers](lib/hegel/collections.ex)
implement filtering with a three-attempt limit, distinct lists, position
sampling and dictionaries. The worker normalizes set order for comparison.

The [variable list reducer](lib/hegel/list_shrink.ex) tracks progress after each pass.
Passes that shortened the list run first on the next sweep, followed
by passes that improved values and then by idle passes. Ties retain
their previous order. Moving a sum between positions has its own
priority, separate from lowering two values together. Fixed pairs
take a separate path because they have no continuation flags.

## Binary trees

Both frontends expose a local `Generators.tree/2` extension backed by
[Hegel.Tree](lib/hegel/tree.ex). It uses the probability profile and
retry rules in the [Python engine](../python/hegel/recursion.py) and
[Go engine](../go/recursive.go). For binary branches the estimated arity
stays exactly two. Each target uses a uniform integer draw, each subtree
has its own span, and a retry keeps the discarded choices in the tape.
The [native tests](test/native_test.exs) verify overflow, retries, forced
markers, failure reproduction and rejection of altered tapes. General
recursive combinators and tree shrinking remain open.

## Counted draws

Both paths use the local [TestCase helper](lib/hegel/test_case.ex) and
[counted reducer](lib/hegel/counted.ex). The helper invokes the integer
generator and draw path of the selected frontend for every value.
The reducer follows the schedules in Aufheben's [Ruby](../ruby/lib/counted.rb)
and [Go](../go/counted.go) implementations. Elixir keeps the attempt
cache and parent stream under a unique process key scoped to one
reduction. Each trial invokes the real callback, and the runner confirms
the final failure from the consumed tape. The [guide](MAINTENANCE.md#counted-integer-draws)
documents limits on count predicates. This helper is an Aufheben
extension to both frontends.

The [address generators](lib/hegel/addresses.ex) are local extensions
available through both generator modules. They build OTP tuples and
16-byte UUID binaries using the selected Elixir frontend. The ordered
network constants follow Hegel's MIT-licensed special.rs via the
[Aufheben Rust port](../rust/src/addresses.rs). The new raw Boolean
option omits the nil flag's copy span. Internal integer fields likewise
record choices without opening their own spans.

Both Elixir paths use [sized choices](lib/hegel/sized.ex) for bytes and
Unicode. The ordered constant strings follow Hegel's MIT-licensed pool
(see [license](LICENSE.hegel)). The generator records one raw binary
or UTF-8 value. Only the worker Base64-encodes binary choices.

The [tape codec](lib/hegel/tape.ex) keeps the type tag when converting
choice nodes to replay inputs. Both kinds produce binaries in the public
API. Tag 3 stores raw bytes and tag 4 stores little-endian UTF-32 scalar
values. Even a byte sequence containing valid UTF-8 cannot satisfy a
text draw on replay.

Both frontends expose the same native
[float sampler](lib/hegel/floats.ex). The default public API remains
finite. The workers enable the tagged IEEE extension to preserve
infinities and NaN payloads during comparison and replay.

The [test case](lib/hegel/test_case.ex) adds `clone/1` to both frontends.
Each child has a process-local stream and a separate cursor. The parent
stores its position at creation. Once the callback ends, the engine builds
the choice tree and releases all descendants, including on interruption.
Draws stay in callback order. The primitive and direct span IDs match
the integer and Boolean labels in the pinned Python oracle.
[Tag 5](lib/hegel/tape.ex) carries a count and nested choices, including
empty children. [Scalar shrinking](lib/hegel/shrink.ex) wraps candidate
integers in the original depth of children and reruns the property on
each deletion, even for repeated interrupted prefixes.

The shared [branch reducer](lib/hegel/branch_shrink.ex) follows the pass
ordering of Aufheben's [Java](../java/src/main/java/dev/hegel/BranchPairShrink.java)
and [Go](../go/clone_siblings.go) implementations. Pair candidates use
signed distances from the simplest legal integer. The engine restores
each offset before calling the property. Sibling candidates use the
creation order of the two streams as their cache key. Deletions still
run the original callback so an interrupted second draw preserves the
first draw and both children’s spans.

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
