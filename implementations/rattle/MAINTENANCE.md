# Maintenance

This experimental library uses two parts of [Rattle](https://github.com/anthropics/rattle). Plain Rattle declares contracts for interval operations. Its [Rust dialect](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/tests/dialect/README.md) implements the sampler. The checked build places both in one Rattle crate. There is no dependency on the Hegel core.

- `boolean(p)` accepts probabilities in the closed unit interval.
- `integer(lo, hi)` wraps `integer64(lo, hi)` for signed 32-bit callers. The worker also supports signed 128-bit and larger integer choices. Narrow intervals use a combined landmark pool. Wider ones mix edges, two landmark pools and the inverse distribution using per-case gamma weights. A CDF gap under 1e-13 switches to a two-word uniform draw. Floating-point agreement and the mixture are empirical. Scalar shrinking uses signed 64-bit distances and unsigned 64-bit ranks for spans up to 4,294,967,295.
- Invalid parameters yield `None`. Rejected and fixed draws consume no random words.

## Bootstrap and initial results

At [fadd92d](https://github.com/yrashk/aufheben/commit/fadd92dfaadb38d25e055d0f1d2e57a9aa270117),
the pinned source bootstrap produced byte-identical stages 4 and 5 on
x86-64 Linux with AVX2, 64 GiB of pod memory and 12 build jobs. The
compiler SHA-256 was
`f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0`.
Bazel 9.3.1 checked the linked worker theorem and verdict with
`--define=checked=off` (recompute proofs). The default AnTT tactic
discharged the contracts of all 17 total functions and methods in
[src/lib.rt](src/lib.rt). As a proof control, changing the conclusion
for an in-range signed replay to `result ≡ None` in a separate copy
failed at `replay_integer-returns`. The Rust-dialect modules receive the
ordinary Rattle checks, with no general panic-freedom or functional
correctness claim for their bodies.

Separately, all eight native library tests and seven worker tests passed.
The standalone verifier matched 477 of 739 frozen generation histories,
skipped 262 and matched all 198 failure replays. The intermediate sample
at 285c778 records 260 matches, 760 unsupported responses and zero differing responses
over 1,020 requests after expanding to 170 families. All six inputs matched in 37 families. The new native build passed 23 tests and checked 32 total declarations. It matched 479 frozen generation histories, skipped 260 and matched all 198 failure replays.
The [fresh native campaign](../../properties/reports/rattle-native.json)
matched all 608 programs in 19 families. The native worker matched all
12 earlier dependent cases and the reduced mutation witness as well.
These observations do not imply full conformance.

## JSON-lines worker

The [worker](worker/src/main.rs) reads a program, seed and budget from each line.
It generates complete observations for fair and weighted flags, small integers,
dependent draws, affine maps, samples, constants, tuples, branches and bounded
lists and sequences within the supported scalar domain. It tracks generator
spans and proposes copies after ten valid callbacks. A tentative mutation can
be repaired during generation. That policy does not apply to failure replay.
Unsupported requests can return an error. Budgets are limited to 10,000,
collection lengths to 1,024 and each callback to 4,096 generator visits.
The JSON parser preserves numeric text and limits nesting to 96.

The Bazel targets are `//worker:worker` and `//worker:worker_test`.
For a **supplementary rustc comparison only**, activate the pinned oracle
environment and run from this directory with a new report path.

```sh
python ../../properties/differential.py --replay-all witnesses/dependent-before.json --worker ./compat-worker.sh
python ../../properties/differential.py --seed 1318699605949374867 --cases 48 --vary-budget \
  --family boolean --family integer --family list --family dependent --family product \
  --family branch --family records --family flags --family palette --family nested \
  --family weighted --out /tmp/rattle-compat-generation.json --worker ./compat-worker.sh
```

Before copy proposals, two of twelve dependent runs differed. The
[reduced case](witnesses/dependent-before.json) required only bounds 0 and 1
and budget 11. The eleventh callback returned three ones in place of three
zeros. All twelve inputs matched after the change, as did 528 fresh runs in
the command above. These compare complete JSON responses under rustc 1.99.1.
They establish neither a native score nor proof of correctness.

## Standalone verification and strict replay

Run `./verify.sh ./bazel-bin/worker/worker` after a native build, or
`./compat-worker.sh --fixtures` for a supplementary check. The verifier
reads a corpus from stdin in `--verify` mode. It compares generated JSON
by type, object keys, array order, exact integer text and binary64 bits.
It separately replays **every** failure even when generation is skipped.
A replay error, altered event or nonidentical blob fails the check.
Generation skips are printed per file. At this increment rustc matched
477 runs, skipped 262 and matched all 198 failure replays in 13 files.

Send a request such as
`{"op":"replay","program":{"kind":"integer","lo":-2,"hi":3,"fail_at":3},"blob":"AAEAAAAACgEAAAAD"}`.
The worker returns the final event and the consumed prefix re-encoded as
a blob. Its replay path has no random stream. Missing, mistyped and
out-of-range ordinary choices and contradictory weighted flags produce errors.
In final replay, a variable-length list reconstructs mandatory continuation
and maximum-length stop markers from its length. Each occupies one slot
even when supplied as a contradictory Boolean or integer. A final forced
stop may be absent. Ordinary continuations still require a Boolean.

The [F220 baseline](witnesses/forced-before.json) matched 7 of 21 probes.
After this change the native worker matched [all 21](witnesses/forced-after.json)
in `properties/list_markers.py` and passed [117 list replay checks](witnesses/list-replay.json). AnTT checked the total `final_marker`
decision for all unsigned 32-bit lengths and optional Boolean inputs.
The parsing, slot consumption and event comparisons have test evidence only.
It accepts canonical base64 envelopes up to 1 MiB of text, with
Boolean bytes interpreted as zero or nonzero and signed or unsigned integer records.
Affine replay uses signed 64-bit bounds and checked results. Lists use
signed 64-bit elements. Dependent draws allow signed 128-bit bounds.
Float, byte and text records can also appear inside clone tapes through
depth 100. Unused fields are checked for framing. As in the oracle, bytes beyond
the declared record count are ignored.

Native builds decode zlib inputs up to 16 KiB compressed with the pinned
[Rattle format library](https://github.com/anthropics/rattle/tree/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/examples/zlib/format).
Its theorem relates decoding to its AnTT model. The rustc harness omits
this branch. The local [encoder](worker/src/deflate.rs) uses fixed Huffman codes
below 48 bytes and builds dynamic trees through 300 bytes. It keeps the
compressed representation only when shorter. Longer tapes and unsupported
tree depths fall back to raw output and may differ from Hegel. The compatibility harness can emit compressed output
but cannot decode it. The signed
integer and Boolean contracts apply to the decoded choices only.
Validation of framing, parsing and end-to-end replay still relies on tests.

## Scalar failures

The worker also handles threshold and window failures, rejection by parity
and divisibility, filter health checks and suppression on signed 64-bit integers with bounded spans
and affine maps. It records five unreported confirmations and the ordered
shrink probes, including rejections and acceptance flags. The checked `wide_rank` doubles a 32-bit magnitude in 64 bits and assigns the positive sign the earlier position for nonzero distances. The rank and
strict descent contracts in `src/lib.rt` cover local decisions. They do
not establish termination, minimality or oracle equality for the search.
The self-hosted worker test draws 128 thresholds and bounds, checks
each accepted descent and compares the final event to blob replay.

Supplementary rustc comparison with hegeltest 0.6.1 and libhegel 0.53.8
matched all 512 cases from the first command. The second intentionally
changes a forced flag. The harness detected 22 of 32 runs (the control
only fires for upper bounds of at least five) and reduced a witness to
the interval 0 through 5 and seed 15561508128416908382.

```sh
python ../../properties/differential.py --seed 4160793309093709897 --cases 64 --vary-budget \
  --family threshold --family even --family mapped --family mapped-even --family sparse \
  --family window --family divisible --family exhausted --out /tmp/rattle-compat-shrink.json --worker ./compat-worker.sh
python ../../properties/differential.py --control --seed 4160793309093709897 --cases 32 \
  --family integer --out /tmp/rattle-compat-control.json --worker ./compat-worker.sh
```

## Contract scope and trust

The `Distance` model is a natural number with a ghost bound of 255.
Its constructor requires that bound. The quantile path calls `project_i64`, checked
for exact clamping on ordered signed 64-bit bounds and rejection of reversed
bounds. The separate unsigned `sample_interval` contract specifies the
result using mathematical addition, including when the sum would overflow
a machine word. The implementation compares the offset to the remaining
span before adding. In contrast, `round_trip` composes encoding with
strict decoding and specifies the identity on the interval and rejection
outside. AnTT checked these obligations. The signed translation, gamma
loop, distribution, PRNG and mutation schedule have no such proof.

The checked build still trusts the pinned AnTT kernel, elaborator,
native extensions, interfaces and cache, the source and dialect lowering
to MIR, logic, library specifications and theorem statements, the driver,
bootstrap toolchain (including Rust, AnTT and musl), Bazel rules, hashes
and caches. We use no local proof axioms. A source bootstrap checks
agreement of two optimized stages, not correctness of the compiler binary.
Do not substitute prechecked proof outputs. Check the linked worker,
since library checks alone do not cover all final obligations.

The [upstream assumptions and known holes](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/docs/THREAT_MODEL_DETAILS.md)
apply, including stale caches, changes during builds and misleading
specifications. The model assumes x86-64-v3 and Linux 6.18 semantics,
normal signals, open standard descriptors, sufficient resources, no
outside modification or special file access and no blocking of required
system calls. The build pod runs kernel 6.8.0-136-generic with the default
container seccomp profile. Equivalence to the model is unverified. Resource
exhaustion can abort even a total function. No IO or whole-worker
termination theorem is claimed. Differential evidence separately trusts
the pinned oracle, serialized observations, harness and comparator.

## CI compiler reuse

[Check Rattle](../../.github/workflows/rattle.yml) runs [ci.sh](ci.sh) on
Linux x86-64 with AVX2. It fetches the exact upstream source revision and
the [unofficial compiler prerelease](https://github.com/yrashk/aufheben/releases/tag/rattle-3237c149-linux-x86_64).
The script pins SHA-256 for Bazelisk, the archive and the extracted
executable. Only the compiler is reused. No prechecked library proofs
are packaged. The workflow checks tests and the linked program, compares
all fixture runs, rejects skips and enforces lower bounds on histories
and exact replays. The script passed on a clean source checkout in the
build pod. A checksum establishes artifact identity, with the release
builder and compiler remaining trusted. To reproduce the source build,
follow the upstream bootstrap above and compare the executable digest.

## Signed generation

The first wider native run differed on four matrix requests. The
[first examples](witnesses/signed-before.json) show both causes. In a
positive tail the inverse distribution missed by 32 at callback 12.
The sampler now uses the positive-tail arithmetic from libm 0.2.16
with its [license](LICENSE.libm) and SunPro notice. A separate failure
at −2^59 had the right choice and the wrong envelope. The encoder now
uses lazy matching and fixed Huffman codes on short tapes.

After both fixes the native verifier matched 545 of 739 generation
histories and all 198 failure replays. It skipped 194 histories. All
1,042 valid scalar probes matched exactly and 640 invalid probes were
rejected. AnTT checked 33 total declarations including signed projection.
At that revision the floating-point operations, multiword product, random word consumption,
compression decisions and full search schedule had test evidence only.

At 888666c the [matrix](../../properties/reports/matrix.json) matched
335 requests including all six in 54 of 170 families. The other 685
requests returned unsupported. This build also matched 240 fresh
signed programs and 255 endpoint edits in four families.

The subsequent native build checked 35 total declarations and passed
26 tests. The worker now uses `fails_window` to classify the filtered
score and `signed_width64` to size integer records. AnTT checked inclusive
membership, rejection on reversed limits and both directions of each
signed width boundary. The width proof does not cover byte extraction,
base64, or the validity of the enclosing DEFLATE stream.

## Counted sequences

For `kind=counted` the worker draws a count in 0 through the supplied
maximum (at most 65) and then that many integers. AnTT checked the
`element_bound` contract, including division by a positive count and
the product bound for sized draws. Final replay consumes exactly the
requested number of elements, rechecks each bound, and evaluates the
predicate on the count. The [count shrinker](worker/src/counted.rs)
handles count-only predicates with positive minima through ten for maxima
through ten, plus empty minima up to a maximum of 65. It follows the
reference pass order including interrupted prefixes and fresh child streams.
The `continuation_size` contract specifies the shorter of the missing suffix
and the remaining budget, rejecting overlong prefixes. The order, search
outcome and cache behavior have test evidence only.

The first supplementary run differed on 19 final envelopes. The
[six-element witness](witnesses/count-compression-before.json) crosses
the dynamic-block threshold. A native regression checks the exact envelope.
The native tests also check minima and replay at counts 0 through 10,
with both uniform and sized bounds.

At 61929ea the native worker matched [all 18 counted and sized families](../../properties/README.md#counted-rattle-comparisons)
in the matrix, bringing the total to 72 of 170 fully matched families
and 443 of 1,020 requests. The remaining 577 were unsupported. Two
counted replay corpora yielded 2,768 matching edits (events and decoded
payloads) and 64 matching full shrink histories (including blob strings).
The native build checked 37 total declarations and passed 28 tests.

## List sums and fixed pairs

The native worker shrinks positive failure thresholds and closed sum
windows for lists of nonnegative integers with lower bound zero.
Variable lengths are limited to 64 elements and an element maximum of
2^32−1. Fixed pairs support maxima through 2^61−1. Interrupted shrink
callbacks retain their partial choice nodes and have empty draws.
The [reducer](worker/src/vector.rs) caches complete trials separately
from exhausted prefixes and uses fresh continuations for neighbor probes.

AnTT checked `shorter_or_earlier`, `pair_precedes` and `pass_priority`.
These cover shorter-length preference, lexicographic pair ordering and
the priority of productive deletions. The worker supplies the equal-length
comparison for variable lists. Neither pass scheduling nor global minimality
is proved. A self-hosted test generates 32 thresholds and bounds and checks
the expected minimum, blob and replay for both shapes. See the
[implementation notes](NATIVE.md) for the source of the pass schedules.

At 0fbd20c all 29 native tests passed and AnTT checked 40 total declarations.
The verifier matched 609 histories, skipped 130 and matched 198 failure
replays. All [256 fresh vector histories](../../properties/reports/rattle-vectors.json)
matched. The matrix reached 88 of 170 complete families with 539 matches,
481 unsupported requests and no differing returned responses.

## Child streams

Creating a child reserves one node in the owner's tape and consumes
four words from that owner in random cases. A child inherits the
mixture weights. The [worker](worker/src/streams.rs) visits streams in
callback order, then fills reserved slots in reverse creation order.
The span labels are wire constants from the pinned oracle. Each nested
tape has its own cursor during replay. AnTT checked the depth increment
and rejection at depth 100. Scheduling, span attribution and tree
serialization rely on tests. Scores and values must fit signed 64 bits.

Child shrinking handles integer leaves with one or two draws, chains
through depth 32, and two single-draw siblings. Each signed displacement
from the interval point nearest zero must fit a 32-bit magnitude.
The reducer reuses the checked `wide_rank` and `pair_precedes` helpers.
Mapping steps to child slots, recovering signed coordinates, cache
invalidation, shrink passes and exact trace agreement remain empirical.

At df26c66 the native worker passed 30 tests and AnTT checked 41
total declarations. It matched 656 of 1,020 matrix inputs across 107
complete families. The 364 other requests were unsupported. All
[368 fresh stream programs](../../properties/README.md#rattle-stream-reductions)
matched as did all 128 Boolean boundary requests introduced in 4387d66.
The verifier still skips 130 frozen generation histories.

## Selection, filtering and duplicates

The [collection worker](worker/src/collections.rs) samples positions
without replacement, preserving repeated values at different positions.
Subsequences sort positions before projection. Dictionary values draw
a Boolean after each key. A filter can interrupt after three misses.
Unique lists and sets retain duplicate attempts on the tape and may
stop early after more than max(3, 2 × distinct count) duplicates.

AnTT checked the exact duplicate cutoff and the inclusive upper bound
for each remaining position. The cutoff uses rounded-up division, so
doubling the count cannot overflow. These local checks leave the order
of retries, collection contents and mutation behavior to native tests
and differential comparisons.

The six-case sample missed an exhausted unique list whose size already
equaled its minimum. A [fresh campaign](witnesses/duplicate-stop-before.json)
found four differences in 16 cases. The reduced input has a single legal
integer, minimum one and maximum two. Four duplicate attempts force a
stop. Omitting the final marker preserved the list but lost the eleventh
choice node. The corrected native worker passed all 16 replays.

## Bounded binary trees

The [tree generator](worker/src/tree.rs) records depth-first branches,
including failed attempts when the leaf budget is exhausted. It accepts
depths up to 64 and positive leaf budgets through 4,096. The checked
`target_index` specifies scaling two 64-bit words as one unsigned value
and bounds the result. Branch probabilities, recursive retries and span
accounting are tested empirically. All 96 fresh varied-budget tree
histories matched, as did all 208 selection and filtering histories after
the duplicate-stop fix.

## Bytes and Unicode

The native worker draws binary, text and filtered character choices.
Lengths are capped at 1,048,576 and text lengths count Unicode scalars.
Character filters cover ASCII, Latin-1 and UTF-8. Strict replay checks
lengths and membership before preserving the original scalar sequence.
AnTT checks the piecewise rank and its bounds in `scalar_rank`.
Range construction, the landmark pool, random selection, serialization
and replay of variable-length sequences remain empirical.

## Binary floating point

The [float generator](worker/src/floats.rs) records the original binary64
choice and rounds only the public binary32 result. Negative zero and
nonfinite choices retain their wire tags and exact bits. The AnTT
contracts in [lib.rt](src/lib.rt) specify the order key and exact
acceptance or rejection of a bit pattern given its key, ordered bounds,
minimum magnitude and NaN permission. The caller supplies those keys
and derives policy from the domain. That wiring, the interpretation of
IEEE encodings, category probabilities, arithmetic, width conversion and
JSON number conversion remain trusted or experimentally tested.

## Wider intervals and network values

The signed 128-bit sampler extends the two landmark pools through
2^65, 10^19, 20! and the larger primorial. The signed 64-bit path
uses the checked cardinality and shares the signed 128-bit fallback. AnTT checks exact
replay and projection for the full signed 128-bit interval. The larger
sampler's interval construction, quantiles and tag encoding have test
evidence. The public result for IPv6 and UUID draws has 32 hexadecimal
digits. IPv4 uses dotted decimal.

The first native network run exposed ten differences in 18 matrix
requests across IPv4, IPv6 and UUIDs. Internal fields had independent
copy spans. With seed 6260705757531687057 and budget 11 the last IPv4
address was 100.64.15.255 instead of 192.0.0.9. The regression test in
[addresses.rs](worker/src/addresses.rs) keeps the outer span and excludes
the internal fields from copy proposals.

## Large signed values

The [worker](worker/src/big.rs) uses signed magnitude internally, decimal
tags on the wire and shortest signed little-endian records on the tape.
It accepts decimal inputs through 4,096 digits. Beyond signed 128 bits
generation uses edge, small landmark and power-of-two pools followed
by magnitude sampling with byte rejection. Scalar shrinking operates on
distances from the projection of zero, bounded by a span of 2^32 − 1.
The failure predicate sums stream draws without machine-word overflow.
Wide divisibility uses nonzero signed 64-bit divisors.

AnTT checks the digit equations and carry bounds for base-256 addition
and decimal input. The canonical representation, loops, magnitude to
binary64 conversion, rejection sampling and wire conversions remain
outside these proofs. Native tests exercise signed boundaries through
2^1024, including short encodings and cancellation. Exact compressed
output is still limited by the encoder's supported block sizes.

## Checked signed sampling

The native stream now calls `sample128` in [lib.rt](src/lib.rt) on the
uniform fallback. For every ordered pair of signed 128-bit endpoints
and two unsigned 128-bit words, AnTT checks exact equality to

```text
lo + floor(((word * 2^128 + extra) * (hi - lo + 1)) / 2^256)
```

The specification uses unbounded arithmetic. The executable computes
the span by biasing signed endpoints into unsigned order and handles
the full 2^128 cardinality separately. The contract also requires an
in-range result and rejection of reversed bounds. Separate contracts
check signed key inversion and exact rejection of out-of-range offsets.
Choosing the random words and deciding when the CDF needs the uniform
fallback remain outside this proof.

A separate build changed only the full-cardinality branch to use zero
in place of the first word. The range property alone would allow it.
AnTT rejected the third return clause of `sample128` for this mutation.
The unmodified build checked 63 total declarations and passed 17 library
and 24 worker tests, the shared matrix and the 16-case catalog recheck.

## List tail proposals

A 32-case run at seed 1013621233 found one difference in 5,440 histories.
The final minimum and failure blob matched. The order of two shrinking
proposals differed. The [reduction](witnesses/sum-window-before.json)
used the supplementary harness for 6,701 attempts. A native run
independently reproduced the reduced input at b73a1aa.

For a six-element list ending in four twos the
[reference block pass](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/sequence.rs)
can exchange the final two pairs of integer and continuation records.
The first changed choice is then a stop flag. At trace index 170 the
four-element proposal must precede the next attempt to lower an integer.
The native reducer now considers tail blocks of two through four elements
after the single-step flag move.

AnTT checks `tail_swap` against a mathematical predicate over list
length, forced prefix, maximum and block width. Its returned starting
position leaves room for two complete blocks. The first moved flag
is outside the forced prefix and the new length is legal and strictly
smaller. Comparing candidate contents and scheduling the passes remain
empirical. The native build checked 17 library and 27 worker tests.

## Exact branch failure blobs

At aac7124, 111 of 192 histories in
[branch-blocks](../../properties/reports/branch-blocks.json) differed
only in the encoded failure blob. All 111 pairs inflated to identical
bytes. The [shortest failing tape](witnesses/branch-block-before.json)
has 135 bytes before compression and two 57-byte integers.

When a longer match starts one byte later, the encoder now retains
that match and its distance. Restarting the search at a threshold of
two could change its search budget and select a different distance.
The native regression checks the entire framed output, including the
compression marker. The native suite passed 17 library and 28 worker
tests. This is empirical evidence. The short encoder handles inputs
of 9 through 300 bytes and falls back to plain records outside that
range. Exact compression for arbitrary tapes remains open.

The [native recheck](../../properties/reports/rattle-branch-blocks.json)
matched 418 histories across four branch reports, including the 192 above.

## Exclusive floating bounds

The worker converts exclusive endpoints to inclusive neighbors at the
requested width before deriving the smallest permitted magnitude, replay
bounds and choice metadata. Both signed zeros advance to the smallest
positive subnormal. Negating the value before and after the step gives
the upper endpoint. This differs from the generator's ordering of the
two binary64 zeros.

AnTT checks the three integer cases of `open_lower_bits` and proves
absence of overflow for all inputs. The worker supplies the sign mask
and handles infinity. Bit conversions, IEEE interpretation, parsing
and generator integration remain empirical. Native generation matched
256 published histories at seed 1469123 and 512 fresh histories at
11301123 (128 per variant with `properties/float_open.py`). The native
suite passed 17 library and 29 worker tests including rejection of
excluded endpoints and acceptance of their nearest legal neighbors.

## Current native evidence

At [cb9d0cd](https://github.com/yrashk/aufheben/commit/cb9d0cd), the native
worker matched all 1,020 [matrix inputs](../../properties/reports/matrix.json)
across 170 families. The standalone verifier matched all 739 frozen
generation histories and 198 failure replays. Two additional catalog runs
matched 6,800 generated histories and 2,342 replays in fresh processes,
including final events and exact failure blobs.
[Commands and reports](../../properties/README.md#rattle-catalog-recheck)
give the seeds and family counts. These finite comparisons leave other
seeds, program shapes and larger inputs open.

The [signed sampler](#checked-signed-sampling) and [V1 decoder](#v1-boolean-replay)
extensions, [tail-swap eligibility](#list-tail-proposals) and the
[open endpoint step](#exclusive-floating-bounds) bring the total to 68 checked declarations. At cb9d0cd AnTT accepted 57 total declarations in [lib.rt](src/lib.rt).
These include interval membership and projection, multiply-high sampling,
local shrink ordering, scalar ranks, ordered floating keys, replay policy
and per-byte arithmetic. The native build checked the linked worker verdict.
The generator, scheduler, interval construction, arbitrary precision loops,
JSON codec and compression do not have end-to-end correctness proofs.

The [CI workflow](../../.github/workflows/rattle.yml) downloads the
[prerelease compiler](https://github.com/yrashk/aufheben/releases/tag/rattle-3237c149-linux-x86_64),
checks the archive and executable hashes, recomputes proofs and runs
the frozen and 16-case catalog checks. The worker needs no Python or
Hegel installation. The external campaign uses the pinned Python oracle.

## Native build to reproduce

Use x86-64 Linux with AVX2. Follow the [upstream bootstrap](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/README.md#building-from-source) at revision `3237c1496bb7566637d2bacf51c67d8c984d4e56`. Set `RATTLE` to the absolute path of the checkout's `rattle/` directory containing `build/rattle`. From this directory, use Bazelisk with the pinned Bazel version.

```sh
bazel build --define=checked=off --override_module=rattle="$RATTLE" //:aufheben //worker:worker
bazel test --define=checked=off --override_module=rattle="$RATTLE" //:aufheben_test //worker:worker_test
./verify.sh ./bazel-bin/worker/worker
```

These targets request the normal proof checks. The upstream research preview is unaudited. Its [threat model](https://github.com/anthropics/rattle/blob/3237c1496bb7566637d2bacf51c67d8c984d4e56/rattle/docs/THREAT_MODEL.md) describes known limitations.

## Compatibility checks performed

```sh
./test.sh
# Optional, in the repository's pinned Python oracle environment
./test.sh --fresh
```

## Additional checked kernels

The [native negative control](../../properties/reports/rattle-control.json)
deliberately changed `was_forced` on the first integer node when the upper
bound was at least five. All 11 altered runs among 16 were detected.
The reduction hit Hegel's slow-shrink limit after 1,850 attempts and
returned bounds 0 through 5. Global minimality is unknown.

## Signed 64-bit replay probes

Run the [external campaign](check_replay.py) in the pinned oracle environment.

```sh
python check_replay.py --seed 328826904109 --cases 32 --worker ./bazel-bin/worker/worker
```

## V1 Boolean replay

The [Boolean](../../properties/reports/v1-decoder.json) and
[integer](../../properties/reports/integer-decoder.json) decoder campaigns
passed 648 and 426 published inputs. Fresh runs at seed 5611006 with
16 generated cases each passed another 584 and 234 inputs including
fixed controls. The historical signed and unsigned formats must emit
minimal signed records. These checks compare decoded payloads and events
and allow different compression of the same payload.

## Compatibility checks performed

The shared `compat-lib.sh` strips totality marks, requires and ensures clauses, ghost fields, the model implementation and the Rattle Drop derive into a temporary file. It compiles the executable statements with rustc 1.99.1, including the unchanged stream module. Library tests cover shrink rank, Boolean encoding, forced bits, signed replay boundaries, budget handling, invalid inputs, non-consuming draws and the distinction between projection and rejection. The Rust-only test transport receives parameters and prints generated values. Python compares the results separately.

The compatibility harness matched **5,568 draws in 174 frozen runs** and **5,006 draws in 256 additional runs**. Hegel generated the latter programs, 64-bit seeds and budgets from master seed 1452057 with hegeltest 0.6.1 and libhegel 0.53.8. These comparisons cover fair booleans and small integers. Rattle's own floating-point library could differ in the gamma accept/reject decisions.

Open areas include multi-block DEFLATE output, general list shrinking, wider numeric domains, floating-point choices, arbitrary clone reduction and general predicates.

## Additional checked kernels

The aa713bc build checked 27 total functions and methods, including these
extensions. The linked worker verdict passed with 11 library and seven
worker tests.

* `bounded_index` implements multiply-high selection using two 64-bit
  products. AnTT proves equality to scaling a concatenated 64-bit
  input once in unbounded natural arithmetic and a strict output bound
  for positive counts. `lazy_index` proves the same formula when
  `needs_word` lets us replace the second word by zero. The stream uses
  that decision to avoid advancing the generator. Neither the random
  source nor the uniformity of its output is proved.
* `signed_width` specifies the least sufficient sign-preserving width
  for a signed 32-bit choice. The signed single-byte encoder, decoder
  and byte round trip are checked, as are the Boolean round trip and
  rejection of non-Boolean and contradictory forced codes. Framing,
  base64 and multibyte payload handling remain outside these contracts.
* `threshold_minimum` independently computes the least legal value at
  or above a threshold, or rejects an empty feasible interval. Its
  [loop invariant](proofs/Invariants.antt) keeps the mathematical minimum
  between the endpoints. The endpoint difference decreases on every
  iteration. AnTT checks termination, arithmetic safety, feasibility and
  minimality for all unsigned 32-bit inputs. The self-hosted property
  compares this search against the production reducer on 128 generated
  thresholds. That last comparison is finite evidence only.

## Signed 64-bit replay probes

A further native build checks `replay_i64` as well (28 total functions
and methods, 20 native tests). Its two-sided contract requires identity
for every in-range choice and rejection of invalid values or intervals.
The first compressed replay pass missed 66 of 1,682 probes because the
program bounds crossed signed 32-bit endpoints. For example, the interval
[2147483647, 2147483658] could not be parsed. The regression test exercises
both boundaries and the tagged minimum signed 64-bit integer.

The native rerun matched 1,042 valid responses, including exact final
events and re-encoded envelopes, and rejected all 640 negative probes.
The campaign compares legacy widths, sign extension, suffix handling,
compressed input, truncation, type errors and out-of-range choices.
It covers 32 generated programs and a directed zero case.

## Uniform fallback proof

The current sampler uses Rattle's 128-bit carrying multiplication in
place of the earlier hand-split word product. Let B = 2^128, w be
the first word, e a possible second word and n the population.
AnTT checked that `uniform_index(w, e, n)` equals
⌊((wB + e)n) / B²⌋ in unbounded natural arithmetic and lies below n
for positive n. This includes the branch which ignores e. The proof
of `need_correction` gives the exact cut on the low residue.
`cardinality64` and `translate64` cover the full signed interval and
reject every excess offset. Uniformity of input words and equivalence
of the floating-point path remain assumptions outside these theorems.

In a separate copy replacing `return high + 1` by `return high` failed
the second return clause of `uniform_index`. The test uses n = 3,
w = (B−1)/3 and e = B−1, for which the correction raises zero to one.
The unchanged build checked 46 total declarations and passed 31 native
tests. All 656 previously matched matrix requests and all 198 frozen
replays still matched.

## V1 Boolean replay

The mixed replay campaign at seed 5611006 exposed a stricter decoder
than Hegel's. The reduced tape `AAEAAAABAg==` contains one Boolean
byte with value 2. The old reader rejected it. V1 interprets it as true
and re-encodes the byte as 1. AnTT checks the nonzero interpretation,
canonicalization and forced-value compatibility. The older `read_flag`
contract applies only to the strict canonical subset.

The upstream zlib decoder requires the checksum to end the input.
After an exact decode fails, the worker tries complete prefixes through
300 compressed bytes. This accepts short streams with trailing bytes or
a second stream while checking the first stream's checksum. Longer first
streams with trailing bytes remain unsupported. Prefix selection, the
base64 codec and binding the decoded bytes to choices have test evidence.

## Public integer callbacks

`stream::check_integer` uses the generator and the checked `simplest`
projection. Bisection is a local reduction strategy with no claim to
the oracle probe order. Run `./test.sh` for the compatibility check
(20 tests and 174 frozen runs at introduction). The native Rattle
workflow runs `./ci.sh` and checks both manual examples in `src/tests.rs`.

## Multi-byte divisibility

The worker sends magnitude bytes in most-significant-first order to
`magnitude_mod`. The [specification](specs/Lib.antt) evaluates the numeral
in base 256 with natural-number residues. The [loop invariant](proofs/Invariants.antt)
relates the current remainder and unread suffix to the complete input.
AnTT checked termination, no panic, rejection of divisor zero, equality
to this fold and the strict remainder bound for any slice length and
any nonzero u64 divisor. Changing 256 to 255 failed the loop preservation
goal. This proof assumes the caller supplies the right bytes. Reversal
and allocation, canonical sign handling, and the equivalence of the fold
to first constructing a natural and dividing once are outside it.

On x86-64 Linux the pinned native Bazel targets passed both manual tasks.
Changing `<= -1` to `< -1` and comparing the capped offset with `x + 1`
failed exactly `negative_draws` and `legal_positions` in the temporary
copy. The worker tests include 4096-bit divisibility. The verifier
matched 739 fixtures and replayed 198 failures with no skips. At seed
609123481, `check_campaign.py --count 16` matched 2,720 histories and
942 failure replays against the pinned oracle across 170 families.

## Compression proof boundary

AnTT checks that each DEFLATE length (3–258) and short-block distance
(1–299) maps to a symbol in the right group with the prescribed number
of extra bits. The low bits fit, and decoding the group and extra value
recovers the input. The worker's guard discharges the two preconditions.
The special length 258 must use symbol 285. Substituting 284 failed its
postcondition. The native suite also compares all 555 cases to separate
base tables. The checked Adler-32 loop covers arbitrary byte slices
and matches the two-sum fold in [the model](specs/Lib.antt).

Match selection, Huffman construction, bit emission, frame assembly,
fallback and byte identity with miniz still require testing. The native
worker matched 1,429 supplemental histories including 418 branch cases,
all 739 fixtures and 198 replays. Seed 80993712 with 18 inputs per family
matched 3,060 histories and 1,071 independently replayed failures.

## Scheduling complete sweeps

The scalar, list and child reducers use [one stable ranking rule](worker/src/schedule.rs).
The [AnTT model](specs/Lib.antt) counts passes with a smaller key or the
same key at an earlier index. `sweep_rank` computes that count for any
priority slice. `sweep_order_law` checks that two ordered keys have
ordered ranks, with the gap at least the number of hits of the earlier
indexed pass. `sweep_finished` detects zero priorities below 2. The
meaning of the three classes is shorter, changed, idle. Scalars and
child passes use only changed and idle.

The seven scalar passes now use a countdown. Values 1–7 describe the
remaining suffix. Values 8–14 also reserve another sweep. A successful
pass repeats immediately except for Neighbors. A return to 7 promotes
the productive passes. `scalar_slot` and `scalar_next` check the index,
retry and restart arithmetic and the exact stop condition. Given a
valid countdown and nonincreasing rank, every completed dispatch
strictly decreases the natural number `14 * rank + ticket`. Returning
an unchanged ticket on an idle pass failed the decrease and countdown
proofs. The driver rejects rank increases.

These contracts concern scheduling after each pass returns. They do
not prove that arbitrary pass bodies terminate, that the callback or
cache makes the correct decision, or that the dialect driver realizes
the model for every history. The specialized pair and counted reducers
still have their own schedules. Stable scatter and dispatch are checked
empirically against a stable sort on all 193,923 priority patterns at
the five supported widths and against nested scalar loops on all 16,384
fourteen-outcome prefixes followed by idle passes.

The native run matched 1,020 matrix inputs, 739 fixtures and 198 replays,
1,429 numeric and branch cases and 768 float histories. The 32-case
catalog run at seed 274517005 matched 5,440 histories and 1,936 replays.
The manual checks, 298 site and integration tests and site build passed.

## Whole-slice integer arithmetic

For a little-endian slice the AnTT model defines its natural magnitude
recursively as the low digit plus 256 times the tail. Its radix R is
256 raised to the slice length. Each mutable loop proves a statement
about the remaining slice that implies the result for the original slice.
All lengths include zero. With input magnitude A, result B and carry c,
the checked total functions establish these identities.

| Operation | Checked postcondition |
| --- | --- |
| Append decimal digit d ≤ 9 | B + R c = 10 A + d and c ≤ 9 |
| Add Y with at most as many limbs | B + R c = A + Y and c ≤ 1 |
| Subtract Y | B + Y + R c = A + R, with c = 1 and B + Y = A when Y ≤ A |
| Two's complement | B + A + R c = R and applying the model again restores the exact original bytes |

The worker uses these routines for decimal parsing, signed arithmetic
and the signed wire codec. AnTT checked the call preconditions. Forcing
the initial subtraction carry to zero failed loop initialization. Native
tests propagate carry and borrow through up to 512 bytes. The worker
still trusts its sign dispatch, comparison of canonical magnitudes,
allocation, byte extension and decimal printing. The contracts cover
each slice operation, leaving composition into whole signed values open.

The native build matched all 1,020 matrix inputs, 739 fixtures and 198
replays, 1,429 supplemental cases and 6,800 fresh histories with 2,387
replays at seed 27314283. Separate translation tests matched 80 scalar
histories and 128 long tapes but exposed 80 unsupported dependent draws.

## Translated dependent intervals

The 80 unsupported requests at 68afda13 used parent bounds outside i128.
The dependent generator now keeps both parent values as signed byte
vectors and derives the third interval from their exact values. Replay
rejects values outside that derived interval even when the outer bounds
permit them. The regression at 2^258 includes reversed parents and an
invalid third value. Generation alone may repair a stale dependent choice.

The native worker passed all 160 published translations, 128 long tapes,
and 384 fresh translations (`translated_integers.py --seed 38135687
--count 96`). Seed 61464146 with 24 cases per family matched 4,080
histories and 1,430 replays. The shared matrix and frozen fixtures also
passed. CI now reruns the four published translation schedules and the
long tapes alongside the float and branch cases. These comparisons are
empirical, including mutation repair and signed interval construction.

## Backreference matching

The compressor calls `match_prefix` on equal-sized, potentially overlapping
windows capped at 258 bytes. Its contract also covers empty and unequal
slices. AnTT checked equality with the recursive common-prefix length and
a bound by each input length. Reversing the mismatch test failed both
the loop invariant and the return goal. Native tests include distances
of one with match lengths 257 and 258. Search windows, hash filtering,
budgeting and lazy selection among competing matches are still outside
the theorem.

At seed 4918637 and 32 inputs per family the native worker matched 5,440
histories and replayed 1,912 failures. The 739 frozen histories, 198
fixture replays, 1,429 supplemental numeric and branch histories, 128
long tapes and 544 translated histories passed. These sets may overlap.
