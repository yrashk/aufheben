# Native Zig engine

## Test the reducer with an even threshold

A rejected case does not count as a failure. Reject odd values and
deliberately fail on even values of 17 or more.

[Build with Zig](#build-with-zig)

```zig
const std = @import("std");
const h = @import("hegel");

fn property(xs: []const i128) h.Verdict {
    if (@rem(xs[0], 2) != 0) return .reject;
    return if (xs[0] >= 17) .fail else .pass;
}

test "smallest even failure" {
    const p = h.Program{ .kind = .integer, .bounds = .{ .lo = 0, .hi = 255 } };
    const opts = h.Settings{ .seed = 7, .budget = 128, .property = property };
    const result = try h.check(std.testing.allocator, p, opts);
    try std.testing.expectEqual(18, result.final.?.draws[0]);
    var buf: [40]u8 = undefined;
    const blob = h.tape.encode(result.final.?.values[0], &buf);
    _ = try h.replayBlob(p, opts, blob);
}
```

### What to expect

The test checks the reduced value, 18, then encodes and replays it. Changing
the threshold changes the expected minimum.

---

## Build with Zig

Build with Zig 0.14.1. From this directory run

```sh
zig build
zig build test
zig-out/bin/worker ../../fixtures
```

Without a path, the worker reads a JSON request per line. It uses a fresh arena for every program. The verifier compares every supported trace and result, then invokes each failure independently using the fixture's blob. On x86_64 Linux, 66 native tests passed. The verifier matched 739 runs, 25,261 callbacks and 198 independent replays with no skips.

## Native properties

The build exposes a module named `hegel`. A property receives the values drawn in one case and can pass, reject or fail. This example shrinks to 18.

`Settings.observe` can inspect generated, confirmation, shrink and final calls. An event's `count` limits its arrays. `values` holds the underlying choices and `draws` includes any affine transformation. Booleans use zero and one in the Zig API. The adapter emits JSON booleans and tagged decimal integers from magnitude 2^63 onward.

## Reproduce the comparisons

Run in the properties directory with the pinned Python oracle environment. The first two seeds generated 1,152 varied-budget programs. The [signed endpoint report](signed-endpoints-before.json) records six cases with the right choices but the wrong blob. Hegel reduced one to a two-value interval starting at −2^63. Encoding a fixed-code DEFLATE block whenever it shortens the body resolved those differences. The final campaign exercises intervals near both i128 limits.

```bash
w=../implementations/zig/zig-out/bin/worker
python differential.py --family boolean --family weighted --family integer \
  --family dependent --family dependent-pool --family unsigned64 \
  --family integer-edges --family integer-landmarks --cases 64 --vary-budget \
  --seed 10899670 --out /tmp/zigfirst.json --worker "$w"
python differential.py --family threshold --family exhausted --family mapped \
  --family even --family mapped-window --family shifted-divisible \
  --family signed-endpoints --family unsigned-threshold --family probability-neighbors \
  --family sparse --cases 64 --vary-budget --seed 857315097 \
  --out /tmp/zigsecond.json --worker "$w"
python differential.py --family integer-tails --family integer-landmarks \
  --family dependent-span --family dependent-unsigned --family signed-wide-tail \
  --cases 96 --vary-budget --seed 129504788 --out /tmp/zigwide.json --worker "$w"
python recheck.py /tmp/zigfirst.json /tmp/zigsecond.json /tmp/zigwide.json \
  reports/dependent-compact-before.json ../implementations/zig/signed-endpoints-before.json \
  --worker "$w"
# Deliberate corruption. Expect a nonzero exit.
python differential.py --family integer --control --seed 372099174 --cases 16 \
  --out /tmp/zigcontrol.json --worker "$w"
```

The original three campaigns plus the compact dependent regression yielded 1,656 generated programs and three reductions. All matched after fixes. Re-running the commands above generates new reports against the corrected worker, so they omit the earlier reductions and separately repeat the saved signed endpoint inputs. The forced-flag control caused 9 of 16 mismatches. The native tests also change a replay predicate and reject stale dependent choices.

## Flat tuples

A program with `.kind = .tuple` accepts up to 66 scalar programs in
`.parts`. The native callback receives a sample index for `.sample` and the
configured `.offset` for `.constant`. The JSON worker resolves the sample
index against the supplied values. Constants occupy draw slots without
adding choice nodes. A passing all-constant tuple terminates immediately.
Singleton integer ranges and samples still record a choice.

The [mixed tuple campaign](../../properties/README.md#zig-mixed-tuples-and-empty-tapes)
checks repeated integers, affine copies, booleans and mixed samples.
The fixed-size `Values` array has 1,025 slots. Use `event.count` for the
active length and `h.scalar(x)` to prepare a single replay value.

## Nested weighted flags

A `composite.Recipe` can carry a weighted flag inside a tuple.
Use `.{ .kind = .weighted, .probability = 0.25 }` for a one-in-four
draw. The sampler records probabilities zero and one as forced nodes
without advancing the random stream. The [native test](src/composite.zig)
compares the same pair of flags with and without this forced prefix,
then checks that the next random words still agree.

The worker matched all 192 histories across plain, forced, fair and
weighted Boolean tuples with budgets through ten. It also matched all
192 repetitions at budget 24, which exercise mutation after the tenth
valid callback. See the [first copy regression](NATIVE.md#copy-candidates-in-weighted-tuples).

## Replay a day of meter readings

A meter stores 96 readings per day, one every 15 minutes. A negative
value means energy flowed back to the grid. A saved day of alternating
`−2` and `3` totals 48. Check whether it reached the alarm threshold.

```zig
var readings = h.tape.Records{};
for (0..48) |_| {
    readings.append(.{ .integer = -2 });
    readings.append(.{ .integer = 3 });
}
var buf: h.tape.Buffer = undefined;
const saved = readings.encode(&buf);
var day = h.Program{
    .kind = .list, .minimum = 96, .maximum = 96,
    .bounds = .{ .lo = -32768, .hi = 32767 }, .fail_at = 48,
};
const opts = h.Settings{ .seed = 0 };
const alarm = try h.replayBlob(day, opts, saved);
try std.testing.expectEqual(96, alarm.count);
day.fail_at = 49;
const quiet = try h.replayEvent(day, opts, saved);
try std.testing.expectEqual(h.Verdict.pass, quiet.verdict);
```

The first replay reproduces the failure. Raising the threshold by one
makes the same recording pass. Use `replayEvent` to inspect either
verdict. A passing result makes `replayBlob` return `error.DidNotReproduce`.
This example exercises replay only. Shrinking long fixed lists remains
unsupported.

## Skip the last meter reading

What if a meter has an extra reading at the end of the day? Store 64
pairs of −2 and +3. Each pair adds one to the total. A Boolean before
each reading says to continue, and one final Boolean says to stop.

```zig
var readings = h.tape.Records{};
for (0..64) |_| {
    for ([_]i128{ -2, 3 }) |value| {
        readings.append(.{ .boolean = true });
        readings.append(.{ .integer = value });
    }
}
readings.append(.{ .boolean = false });
var buf: h.tape.Buffer = undefined;
const saved = readings.encode(&buf);
var day = h.Program{
    .kind = .list, .maximum = 128,
    .bounds = .{ .lo = -2, .hi = 3 }, .fail_at = 64,
};
const opts = h.Settings{ .seed = 0 };
const alarm = try h.replayBlob(day, opts, saved);
try std.testing.expectEqual(128, alarm.count);
day.maximum = 127;
const quiet = try h.replayEvent(day, opts, saved);
try std.testing.expectEqual(127, quiet.count);
try std.testing.expectEqual(h.Verdict.pass, quiet.verdict);
```

| Maximum | Last reading | Total | Alarm at 64 |
| ---: | ---: | ---: | --- |
| 128 | +3 | 64 | Fires |
| 127 | −2 | 61 | Silent |

The shorter replay must stop even though the recording says to
continue. Set `day.fail_at` to 61 and the alarm fires again. The
[regression test](src/hegel.zig) repeats this experiment with 32-bit
endpoints and checks the exact bytes saved after the last reading drops out.

## Bounded lists

Use `.kind = .list`, `.minimum` and `.maximum` for lists. Blob replay handles
up to 128 elements. Generation supports 96 elements at a fixed length
and 66 at a variable length. Set `.bounds` for an integer list or provide one scalar
element program in `.parts`. The callback receives exactly the elements
drawn. The observer also receives continuation metadata for variable
lengths. Fixed lengths have no continuation choices. Mutation tracks the
element count so a short list and a longer zero-padded list stay distinct.

The [generation checks](../../properties/README.md#zig-bounded-lists)
exercise integers, booleans and sampled values. The worker can also shrink
fixed pairs of nonnegative integers with a lower bound of zero and a sum
threshold. The reducer tries individual simplifications and redistributes
values across the pair. It stops after 500 accepted improvements.

For variable lists of integers from zero through an inclusive upper
bound, use a native property callback or set a sum threshold directly.

```zig
const p = h.Program{
    .kind = .list, .minimum = 2, .maximum = 10,
    .bounds = .{ .lo = 0, .hi = 1 }, .fail_at = 1,
};
const opts = h.Settings{ .seed = 12128749746589158075, .budget = 1 };
const e = (try h.check(std.testing.allocator, p, opts)).final.?;
try std.testing.expectEqualSlices(i128, &.{ 0, 1 }, e.draws[0..e.count]);
```

In this example the observer sees two identical interrupted attempts
after a deletion. Each consumes a forced continue, the value 1 and
another forced continue. The next element is missing. For partial events
`event.partial` names the next expected choice, either `.marker` or
`.element`. The [differential checks](../../properties/README.md#zig-variable-list-reduction)
cover minima of zero, one and two. For minima three through five, the
two campaigns below had 55 differences before the repeat-cut and tape
fixes. Zig matched all 88 generated programs and two reduced cases,
including 90 independent replays and 90 changed predicates. Other
predicates and larger minima still need separate differential evidence.

Run from `properties/` with hegeltest 0.6.1 and libhegel 0.53.8.

```sh
w=../implementations/zig/zig-out/bin/worker
python list_minima.py --worker "$w" --out /tmp/minfresh187.json --seed 1451873 --cases 64
python recheck.py reports/list-minima-before.json /tmp/minfresh187.json --replay --check-fixed --worker "$w"
```

## Replay and pair checks

`replayBlob` requires a failing verdict. Use `replayEvent` to inspect a
passing callback after changing the predicate. Replay checks the types
and bounds of consumed choices and re-encodes only that prefix. A tape
holds up to 1,025 integer or Boolean records, including decisions from
abandoned tree attempts. The reader accepts raw and zlib bodies. The
writer tries fixed Huffman codes below 48 bytes and dynamic codes for
48 through 8,192 bytes. It redistributes overlong codes to fit the
seven-bit header and fifteen-bit data limits. It keeps the raw body if
compression saves no space or the body exceeds 8,192 bytes. Longer bodies
can produce different bytes from Rust.

Run these checks from `properties/` using the pinned oracle environment.

```bash
w=../implementations/zig/zig-out/bin/worker
python signed_lists.py --worker zig "$w" --out /tmp/zig-signed-lists.json
python differential.py --family fixed-pair-sum --family fixed-pair-bytes --family fixed-pair-wide --cases 128 --vary-budget --seed 1451743 --out /tmp/z174after.json --worker "$w"
python recheck.py reports/zig-pair-limit-before.json reports/{fixed-pair-before,fixed-pair-bytes,fixed-pair-fresh,fixed-pair-wide,fixed-pair,ocaml-pairs-small,ocaml-pairs}.json --worker "$w" --replay --check-fixed
python pair_replay.py reports/fixed-pair-wide.json --worker "$w"
python -S mixed_campaign.py --offline reports/prefix-integers.json --worker "$w"
python mixed_campaign.py --integer-tapes --cases 128 --seed 1451741 --worker "$w"
python recheck.py reports/{erlang-sum-before,elixir-list-before,elixir-deletion-before,sum-continuation-before,sum-required-triples-before,sum-pairs-before,sum-triplets-fresh,java-sums-fixed,java-sum-bytes,fixed-pair-wide}.json --replay-only --check-fixed --worker "$w"
```

All 384 fresh pair programs matched. The saved campaigns matched 1,600
generated programs and four reductions, with 1,008 failure replays and
1,008 changed predicates. Fourteen wide failures yielded 42 prefix checks
and 42 negative controls. The mixed campaigns covered 64 saved and 128
fresh tapes. The final command checked 906 replays and 906 changed
predicates including passing callbacks and consumed bytes. It skipped
414 nonfailures. See the [limit regression](../../properties/README.md#fixed-pair-improvement-limit).

## Positions, dependent lists and filters

Use `.permutation` or `.subsequence` with `.population` up to 66. The
callback sees original positions, so equal elements can be sampled
separately. Subsequences preserve source order. A `.dict` uses alternating
key positions and Boolean values, up to 33 entries. The worker accepts
distinct string keys. Exhausting the available positions ends a draw
without a final continuation marker.

For `.flatmap`, choose bounds within 0 through 65. The first choice
determines how many Boolean values follow. For `.filter`, specify
integer bounds and a positive `.divisor`. The property receives the first
nonmultiple. Observers see up to three attempts, including interruptions
when all three fail. General predicates and shrinking these structures
remain open.

Run from `properties/` in Bash with the pinned oracle and Racket installed.

```bash
w=../implementations/zig/zig-out/bin/worker
python differential.py --family permutation --family subsequence --family repeated-populations --family flatmap --cases 128 --vary-budget --seed 1451761 --out /tmp/z176.json --worker "$w"
python differential.py --family dict --family dict-capacity --cases 128 --vary-budget --seed 1451762 --out /tmp/zdict176.json --worker "$w"
python recheck.py /tmp/z176.json /tmp/zdict176.json reports/{clojure-flatmap-before,cpp-dict-before,java-dict-capacity,repeated-populations}.json --worker "$w" --worker "racket ../implementations/racket/worker.rkt" --worker "python -S ../implementations/python/worker.py"
python differential.py --family filter --family filter-boundaries --cases 192 --vary-budget --seed 1451764 --out /tmp/fz176.json --worker "$w"
python differential.py --family discard --cases 96 --vary-budget --seed 1451766 --out /tmp/discard176.json --worker "$w"
python recheck.py reports/zig-filter-before.json /tmp/fz176.json /tmp/discard176.json --worker "$w"
# Deliberate removal of a retry. Expect a nonzero exit.
python differential.py --family filter --cases 16 --control --seed 1451765 --out /tmp/fneg176b.json --worker "$w"
```

The three workers matched 768 fresh and 260 historical collection programs
plus three reductions. Zig matched 480 fresh filter and discard cases and
the [first filter campaign](../../properties/reports/zig-filter-before.json)
(seed 1451763, 96 varied-budget cases per filter family and two reductions).
The retry control detected all 16 corruptions.

## Nested choices and uniqueness

Use `hegel.composite.check` with a `Recipe` and a callback receiving a
`Value`. For example, this property checks a list of distinct integers.

```zig
const h = @import("hegel");
const c = h.composite;

fn distinct(_: ?*anyopaque, value: c.Value) h.Verdict {
    for (value.array, 0..) |x, i| {
        for (value.array[0..i]) |y| {
            if (x.integer == y.integer) return .fail;
        }
    }
    return .pass;
}

test "no duplicate integers" {
    const std = @import("std");
    const p = c.Recipe{ .kind = .unique, .bounds = .{ .lo = 0, .hi = 3 },
        .minimum = 2, .maximum = 5 };
    const result = try c.check(std.testing.allocator, p, .{
        .seed = 17, .budget = 32, .property = distinct,
    });
    try std.testing.expectEqual(h.Status.pass, result);
}
```

Tuple and branch recipes take child recipes in `.parts`. Sequences take
one child. Values and choice nodes are borrowed during callbacks. Save
the bytes from `Event.encode` to replay with `hegel.composite.replay` and
a caller-owned arena. A failing callback runs five confirmations and a
final replay without minimization. The worker supports passing composite
programs and explicit replay. Maximum recipe depth is 32 below the root,
maximum collection length is 1,024, each case permits 65,536 recipe
invocations and the blob codec accepts up to 1,025 choices. An impossible
unique minimum can trigger a native filter health check. Python rejects
that construction up front, so the health check is a Zig-only test.

Run in Bash from `properties/` with the pinned oracle and the five workers built.

```bash
b=../implementations
w=$b/zig/zig-out/bin/worker
python differential.py --family product --family records --family nested --family nested-limits --family nested-alias-paths --family branch --family alias-branches --family mixed-records --family set --family unique --family unique-pressure --family unique-precision --cases 96 --vary-budget --seed 1451801 --out /tmp/z180a.json --worker "$w"
python recheck.py /tmp/z180a.json reports/{swift-nested-before,java-nested-limits,unique-pressure}.json --worker "$w" --worker "$b/odin/build/check" --worker "$b/swift/nassersala/.build/debug/Check" --worker "$b/swift/semantical/.build/debug/Check" --worker "racket $b/racket/worker.rkt"
python recheck.py reports/{erlang-sum-before,elixir-list-before,elixir-deletion-before,sum-continuation-before,sum-required-triples-before,sum-pairs-before,sum-triplets-fresh,java-sums-fixed,java-sum-bytes,fixed-pair-wide}.json --replay-only --check-fixed --worker "$w"
python -S mixed_campaign.py --offline reports/prefix-integers.json --worker "$w" && python mixed_campaign.py --integer-tapes --cases 128 --seed 1451803 --worker "$w"
# Deliberate corruption. Both commands should exit nonzero.
python differential.py --family nested --control --cases 16 --budget 11 --seed 1451802 --out /tmp/z180control.json --worker "$w"
python differential.py --family unique-pressure --family unique-precision --family set --family unique --control --cases 24 --budget 12 --seed 1451804 --out /tmp/z180uc.json --worker "$w"
```

All five workers matched 1,152 fresh programs, 272 historical programs
and one reduction. Zig also passed 906 independent replays and 906
changed predicates, plus 64 saved and 128 fresh integer tapes.
The nested control detected 16/16 alterations. Removing a duplicate
attempt changed 86 of 96 programs and the comparator detected all 86.

## Count-prefixed draws

For generation, use `.kind = .counted` with bounds from zero to a maximum of 65.
The property receives the count followed by that many integers.
Set `.sized = true` to divide the element maximum by the count,
rounding down. A failed count predicate can shrink to zero across the
whole range. Positive minima support maxima through ten. Search order
for arbitrary predicates on the suffix remains unverified.

A mutation that increases the count may invalidate an existing element.
Generation repairs that choice before drawing the missing suffix. Replay
requires a legal prefix and emits only the records it consumed.
Interrupted shrink callbacks expose the count and all completed draws.
The property runs only on complete inputs.

Replay can use a much larger maximum. Its 1,025 slots hold the count and up to 1,024 elements. Try this in the Zig directory after building the worker.

```bash
printf '%s\n' '{"op":"replay","program":{"kind":"counted","lo":0,"hi":2147483647,"sized":true,"fail_at":2},"blob":"AAMAAAAACgEAAAACAAoBAAAAAQAKBAAAAP///z8="}' | zig-out/bin/worker
```

Expect `draws` of `[2, 1, 1073741823]` and a `fail` verdict because the
count reaches two. With `sized` enabled, the last reading is exactly at
the limit of `floor(2147483647 / 2)`. Change `hi` to `2147483645` and
replay rejects the same tape because the limit falls by one.

From `properties/`, after building the worker with Zig 0.14.1:

```bash
w=../implementations/zig/zig-out/bin/worker
python recheck.py reports/{zig-counted-before,counted-three-wide,counted-two-fresh,go-counted-before,counted-continuation-before}.json --worker "$w" --replay --check-fixed
python counted_replay.py reports/counted-replay.json --worker "$w"
python counted_replay.py reports/counted-replay-shrunk.json --all-histories --worker "$w"
python differential.py --family counted-continuation --control --cases 24 --budget 2 --seed 1451902 --out /tmp/zig-control.json --worker "$w"
```

The last command deliberately drops one completed element from long
interrupted probes. It should report differences while preserving the
final failure. The replay checks include 128 original tapes, 64 minimized
tapes and their full histories, plus edited bounds, counts, types and
predicates.

## Limits

Supported programs cover ordinary and weighted booleans, arbitrary-width scalar and dependent integer generation and i128 composite integer ranges, affine transforms with i128 outputs, rejection, filter suppression, exhaustion, and dependent integer triples. The worker limits budgets to 100,000. General multi-choice shrinking, arbitrary-precision shrinking beyond i1096, shrinking nested lists, float shrinking, state machines, database and search are open. Matching finite traces does not establish full conformance.

See the [implementation notes](NATIVE.md) for source provenance.

### Shrinking after a deletion

The native tests include an observer for the first six probes after a
successful deletion in F163. With Zig 0.14.1 the worker also matched 417
histories including 268 failure replays and 268 changed predicates. Run
from `properties/` using Bash and the [fresh 40 cases](../../properties/README.md#list-order-checks-after-the-scheduler-change).

```bash
python recheck.py reports/{list-multiple-high-before,list-minima-before,ruby-list-minima-before,list-minima-multiple,list-minima-extra,list-extra-boundary,nim-redistribution-before,pair-limit,pair-cache,fixed-pair-wide}.json /tmp/after190.json --replay --check-fixed --worker ../implementations/zig/zig-out/bin/worker
```

## Binary trees

Pass a tree recipe to `hegel.composite.check` or `hegel.composite.replay`.
For example, this recipe produces integers or nested pairs of values.

```zig
const tree = hegel.composite.Recipe{
    .kind = .tree,
    .max_depth = 5,
    .max_leaves = 7,
    .parts = &.{.{ .kind = .integer, .bounds = .{ .lo = -3, .hi = 3 } }},
};
```

Each branch is a two-element `.array`. The single child recipe draws the
leaves. The depth limit is 64 edges and the leaf budget must be positive.
The choice tape retains decisions from abandoned attempts. A full tree
with 64 leaves uses 194 choices including its target and stop marker.
General recursive shrinking remains open.

From `properties/` with the pinned oracle, the following checks matched
11 marker probes, 128 replay programs and 128 fresh variable-budget
programs on Zig 0.14.1.

```sh
w=../implementations/zig/zig-out/bin/worker
python tree_markers.py --worker zig "$w" --out /tmp/zigmarkers198.json
python tree_replay.py reports/haskell-trees.json --worker "$w"
python differential.py --family tree --family tree-limits --family tree-budgets \
  --family tree-capacity --seed 1451982 --cases 32 --vary-budget \
  --out /tmp/zigtrees198.json --worker "$w"
```

## Arbitrary-width integer generation

Use a run-scoped arena for `hegel.arbitrary.Generator`. With the final
argument set to `true`, it draws two endpoints and a third integer in the
closed interval between them. For a scalar, pass `false` and read slot zero.

```zig
var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
defer arena.deinit();
const a = arena.allocator();
var low = try hegel.arbitrary.Big.initSet(a, 1);
try low.shiftLeft(&low, 4096);
var high = try hegel.arbitrary.Big.init(a);
try high.addScalar(&low, 32);
var g = try hegel.arbitrary.Generator.init(a, 42, 24, .{ .lo = low, .hi = high }, true);
while (try g.next()) |row| {
    const range = hegel.arbitrary.Range.between(row[0], row[1]);
    std.debug.assert(row[2].order(range.lo) != .lt and row[2].order(range.hi) != .gt);
}
```

Treat the rows and bounds as immutable until the arena is released. A
copied endpoint changes the third interval, so the generator recomputes
that interval and repairs an out-of-range third draw. Only the probability
calculation uses a saturated floating-point distance. The endpoints and
the returned values retain every limb. The worker uses this generator for
unfiltered passing runs beyond the fixed-width paths. Failure generation and
shrinking still require the fixed-width APIs below.

## Replay an arbitrary-width integer

Use the same arena for the bounds, decoded integer and returned blob.
For example, this compressed V1 tape stores −129 with an extra sign byte.

```zig
const big = hegel.arbitrary;
const x = try big.Big.initSet(a, -129);
const y = try big.Big.initSet(a, -128);
const saved = try big.replay(a, big.Range.between(x, y), "AXicY2QAAi5mIFH//z8ABPkCjA==");
std.debug.assert(saved.fails(x, x));
std.debug.assert(!saved.fails(y, null));
```

The first check fails the property exactly at −129. Raising the threshold
to −128 makes the same draw pass. Excluding −129 from the generator bounds
instead returns `error.InvalidReplay`. The worker applies this rule to
unfiltered scalar integers. It validates all declared choices, then returns
only the consumed integer with redundant sign bytes removed. Raw and
zlib-compressed inputs are supported up to 1 MiB of inflated data.

## Scalar integers beyond i128

Use `hegel.wide.check` with `hegel.wide.Settings` for signed integers up to
1,096 bits. The callback receives the context and an `i1096` value. The worker
uses this path for scalar integer constraints or thresholds above i128 through i1096. Nested recipes still use i128.

```zig
const edge = @as(i1096, 1) << 127;
const settings = hegel.wide.Settings{ .lo = edge - 3, .hi = edge + 257, .seed = 42 };
const result = try hegel.wide.check(allocator, settings);
```

Encode a failing `result.final.?` with `hegel.tape.encodeWide` and a
`hegel.tape.WideBuffer`. Pass the resulting blob to `hegel.wide.replay(settings, blob)`
to inspect the event under the same or a changed predicate. Shrinking
requires that the bounds fit i128 after translating a strictly positive
interval to start at 1 or a strictly negative interval to end at −1.
The property receives full-width values throughout.

From `properties/`, using Zig 0.14.1 and the pinned oracle, the first seed
matched 128 varied-budget programs, 89 independent replays and 89 changed
predicates. The second seed matched all 512 additional programs.

```sh
w=../implementations/zig/zig-out/bin/worker
python differential.py --family integer-i128-seam --family i128-failure \
  --family wide-offset-failure --family wide-residue --seed 1451991 \
  --cases 32 --vary-budget --out /tmp/zigwide199.json --worker "$w"
python recheck.py /tmp/zigwide199.json --worker "$w" --replay --check-fixed
python differential.py --family integer-i128-seam --family i128-failure \
  --family wide-offset-failure --family wide-residue --seed 1451992 \
  --cases 128 --vary-budget --out /tmp/zigwide199b.json --worker "$w"
```

The 1,096-bit path covers both signs of 2^1024, including intervals that
cross zero. The sampler caps the CDF argument at the largest finite f64.
It retains exact endpoints and samples the magnitude with integer
arithmetic. Native tests compare the compressed bytes at 2^1024, −2^1024−1, 2^1087
and a 118-byte integer with a repeating seven-byte sequence.

The following varied-budget campaign matched all 192 programs, 128
independent replays and 128 changed predicates.

```sh
w=../implementations/zig/zig-out/bin/worker
python differential.py --family bigint --family replay-block-width \
  --family replay-block-pattern --cases 64 --seed 1452001 --vary-budget \
  --out /tmp/zigwide200b.json --worker "$w"
python recheck.py /tmp/zigwide200b.json --worker "$w" --replay --check-fixed
```

Integer and affine replay validate every declared record, including unused
clones up to depth 100. An unknown tag or truncated child invalidates the
tape. Extra bytes after the declared records are ignored. Re-encoding
includes only the consumed scalar.

From `properties/`, the signed boundary check matched 58 raw and zlib
variants. The seeded scalar campaign matched another 1,522 variants.

```sh
w=../implementations/zig/zig-out/bin/worker
python scalar_replay.py --signed-boundary --worker "$w"
python scalar_replay.py --seed 328826904109 --cases 32 --worker "$w"
```

## IP addresses and UUIDs

Use a `hegel.composite.Recipe` with `.kind = .ipv4` for a network-order
`u32`. Set `.subnet = .{ .base = 0xc0000200, .prefix = 24 }` to include
both endpoints of a canonical IPv4 subnet. A recipe with `.kind = .ipv6`
returns a `u128`. Set `.mixed = true` to receive either the `.ipv4` or
`.ipv6` variant. A `.uuid` recipe returns a `u128`. Versions 1 through 5
set the version and RFC variant bits. Only version zero, the unversioned
default, can opt into the nil branch with `.allow_nil = true`.

From `properties/`, this campaign matched 256 generated programs. The
[native tests](src/composite.zig) also replay a combined IP and UUID
failure with a changed predicate. General address shrinking remains open.

```bash
python differential.py --family ipv4 --family ipv4-boundaries --family ipv6 --family uuid \
  --seed 1452045 --cases 64 --vary-budget --out /tmp/zig-addresses.json \
  --worker ../implementations/zig/zig-out/bin/worker
```

### Sized byte strings and Unicode

Use `h.sized.Generator.init(arena, seed, budget, .binary, 0, 32)`
and iterate with `while (try g.next()) |bytes| { ... }`. For text use
`.{ .text = null }` for Unicode, `.{ .text = "abc🙂" }` for a custom
alphabet, or `.{ .characters = .{ .low = 65, .high = 90 } }` with
both lengths set to one. Lengths count bytes or Unicode scalars,
respectively. The arena owns the returned slices. The generator checks
bounds up to 1,024. Call `try g.replay(blob)` to obtain the validated
`value` and consumed `blob` without advancing the iterator.

On Zig 0.14.1, 480 varied-budget cases matched at seed 1452054.
From `properties/` after building the worker, run

```bash
python differential.py --cases 48 --vary-budget --seed 1452054 \
  --family binary --family byte-lengths --family byte-plateau --family text \
  --family alphabet --family alphabet-order --family unicode --family unicode-seams \
  --family character-filters --family string-boundaries --out /tmp/zig205.json \
  --worker ../implementations/zig/zig-out/bin/worker
```

All 320 standalone replay cases matched with raw and compressed tapes.
The check also removes the last choice when present and expects rejection.
Run from `properties/` with the same worker.

```bash
python address_replay.py reports/clojure-sized.json \
  --worker zig ../implementations/zig/zig-out/bin/worker --out /tmp/zig-sized-replay.json
```

## Floating-point choices

`hegel.floats.Generator` yields pairs of the raw binary64 choice and the
value seen by the property. For example, the first random choice at seed
9 exceeds the finite binary32 range. Its projection uses the mantissa
and the requested interval. Replay reads the raw bits and applies that
projection again.

```zig
const domain = try hegel.floats.Domain.init(32, -std.math.inf(f64), std.math.inf(f64));
var g = try hegel.floats.Generator.init(9, 1, domain);
const x = g.next().?;
var buf: [40]u8 = undefined;
const replayed = try domain.replay(x.encode(&buf));
try std.testing.expectEqual(x, replayed);
```

All 288 fresh programs, 36 bounds checks, 864 standalone replay cases and
2,169 saved generation comparisons matched on x86_64 Linux. Reproduce
from `properties/` in the oracle environment.

```bash
w=../implementations/zig/zig-out/bin/worker
python differential.py --seed 1452083 --cases 32 --vary-budget \
  --family float32 --family float64 --family float-adjacent --family float-bounds \
  --family float-extremes --family float-fraction --family float-normal-seam \
  --family float-subnormal --family float-zero --out /tmp/zig208.json --worker "$w"
python float_bounds.py --worker zig "$w" --out /tmp/zigbounds208.json
python address_replay.py reports/rust-floats.json --worker zig "$w" --out /tmp/zigreplay208.json
python report_matrix.py reports/{rust-floats,rust-adapted-floats,float-rank-before,float-zero-before,float-zero-neighbor,java-floats-before}.json \
  --worker zig "$w" --out /tmp/zigg208.json
```

## Mixed primitive tuples

The worker uses one random stream for all fields. Each replay consumes a
typed prefix, preserves raw float bits and normalizes nonzero Boolean bytes
to one. Before this change even a float followed by a Boolean was rejected
as unsupported. Try width 32 and seed 25 with a one-call budget. The
same regression is part of every unbounded campaign below.

With Zig 0.14.1, hegeltest 0.6.1 and libhegel 0.53.8, these campaigns
passed 69, 129 and 133 programs, including fixed probes. They check
generation, reverse replay, every tuple prefix and incompatible layouts.
The integer-only controls passed 64 saved and 128 generated programs.

```bash
cd ../../properties
w=../implementations/zig/zig-out/bin/worker
python mixed_campaign.py --seed 1452085 --cases 64 --unbounded --repeated --seams --worker "$w"
python mixed_campaign.py --seed 1452086 --cases 128 --repeated --seams --worker "$w"
python mixed_campaign.py --seed 1452087 --cases 128 --unbounded --repeated --seams --worker "$w"
python -S mixed_campaign.py --offline reports/prefix-integers.json --worker "$w"
python mixed_campaign.py --integer-tapes --cases 128 --seed 1451803 --worker "$w"
```

The mixed path expects one typed choice per primitive field. It excludes
empty text alphabets, nested mixed structures and general float shrinking.

## Cloned streams

A plan starts with stream zero. Each clone consumes four words from its
parent, inherits that case's distribution parameters and gets the next
stream number. The property sees integers in draw order, including
Booleans represented by zero and one. Each stream keeps its own tape
position when the plan revisits it.

```zig
const std = @import("std");
const h = @import("hegel");

fn limit(_: ?*anyopaque, draws: []const i1096) h.Verdict {
    return if (draws[0] >= 17) .fail else .pass;
}

test "counterexample in a child stream" {
    const plan = try h.branches.Plan.init(&.{
        .{ .op = .clone },
        .{ .op = .int, .source = 1, .hi = 100 },
    });
    const options = h.branches.Settings{
        .seed = 7,
        .budget = 80,
        .property = limit,
        .shrink = true,
    };
    var buffer: h.tape.Buffer = undefined;
    const result = try plan.check(std.testing.allocator, options, &buffer);
    try std.testing.expectEqual(h.Status.fail, result.status);
    const replay = try plan.replay(options, result.blob.?, &buffer);
    try std.testing.expectEqual(h.Status.fail, replay.status);
}
```

The plan borrows its steps. The property and observer borrow their draws
for one callback. A returned blob uses the supplied output buffer.
`Plan.replay` checks every consumed type and bound and returns either
`.pass` or `.fail` so a changed property can inspect an old failure.

Plans allow 128 steps, at most 100 levels of nesting, and signed
`i1096` values. Shrinking covers a single integer at the end of a
chain, a pair in the same child, and one integer in each of two
siblings. Each interval must span at most `maxInt(i128)`. A shared
child requires identical intervals or two zero-based intervals.
Mixed or larger layouts support generation and replay only. The tests
do not establish conformance for arbitrary generators or callbacks.

From `properties/` with hegeltest 0.6.1 and libhegel 0.53.8, run

```bash
w=../implementations/zig/zig-out/bin/worker
families=()
for f in $(python -c 'from differential import SALT_ORDER; print(*(f for f in SALT_ORDER if f.startswith("clone-")))'); do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --cases 24 --vary-budget --seed 1453112 --out /tmp/zig-clones.json --worker "$w"
python recheck.py /tmp/zig-clones.json --replay-only --check-fixed --exact-blob --worker "$w" --record /tmp/zig-strict.json --ids zig
python clone_prefix.py --worker zig "$w" --out /tmp/zigprefix.json
python report_matrix.py reports/{child-limits,branch-blocks-before,branch-blocks,branch-probe,branch-blocks-shrink}.json \
  --worker zig "$w" --out /tmp/zig-history.json
python branch_blocks.py --cases 72 --seed 1453113 --varied --out /tmp/zig-varied.json --worker "$w"
python branch_blocks.py --cases 32 --seed 1453114 --shrinking --out /tmp/zig-shrinking.json --worker "$w"
```

All 624 fresh histories across 26 families matched. Each of the 411
failures also matched under independent replay and a changed predicate.
All 42 prefix controls passed. The original encoder matched 144 of 454
saved programs at `55cd8ff`. It missed cross-record matches and left long
tapes uncompressed. At `a9c611a` all 454 matched, along with 72 varied
and 32 shrinking fresh cases.

## Which readings enter the total?

A packet holds `[2, 1, 33, 66]`. The first number requests two readings.
The meter therefore reports **1 + 33 = 34**. The spare 66 stays unread.
Run this after building the worker to move the alarm threshold by one.

```sh
for floor in 34 35; do
  printf '{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":66,"sized":true,"multiple_of":17,"fail_at":%s},"blob":"AXicY2EAAi5GIMEEoRghlCKEcgIABPcAlw=="}\n' "$floor" |
    zig-out/bin/worker | grep -o '"verdict":"[a-z]*"'
done
```

Expect `fail` at 34 and `pass` at 35. Both runs admit the total because
34 is divisible by 17. Change the divisor to 3 and remove the `grep`
pipeline to see the rejection error.

## Can the same packet trip the alarm?

Set an alarm at 13 and give each reading a limit of 10. Then share
the same limit across the whole packet. Use the same seed both times.

```sh
for shared in false true; do
  printf '{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":%s,"fail_at":13,"shrink":false}}\n' "$shared" |
    zig-out/bin/worker | grep -o '"draws":\[[0-9,]*\]\|"status":"[a-z]*"' | awk '!seen[$0]++'
done
```

The first run fails with `[3,7,3,3]`. The readings sum to exactly 13.
With the shared limit each of three readings can reach at most 3.
This time `[3,2,1,1]` passes. Set `shrink` to `false` explicitly to
keep the first failure unchanged.

## What if an empty packet fails?

Lower the alarm threshold to zero. The same readings still fail, but
so does a packet with no readings. Ask the runner to shrink it.

```sh
printf '%s\n' '{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":0,"shrink":true}}' |
  zig-out/bin/worker | grep -o '"draws":\[[0-9,]*\]' | sed -n '1p;$p'
```

The first draw is `[3,7,3,3]`. The last is `[0]`, the count alone.
Its total is zero.

## Which reading keeps the alarm on?

Raise the threshold to one. This time the empty packet passes.
Look for the first shorter packet that still fails.

```sh
printf '%s\n' '{"seed":38,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":1,"shrink":true}}' |
  zig-out/bin/worker | sed 's/^.*"trace":\[//' | grep -o '"draws":\[[0-9,]*\]' | awk '!seen[$0]++' | head -4
```

The runner starts from `[3,1,10,4]`. It tries `[0]`, keeps `[1,1]`,
then tries `[1,0]`. The last attempt passes. The smallest failure is
one reading of one.

Change the seed to `275` and replace `awk` and `head` with
`sed -n '7,12p'` to see the first six shrink attempts. From
`[3,7,3,3]`, the runner keeps `[1,7]`. The packet `[1,0]` passes.
It tries seven twice as a count, but neither attempt supplies any
readings. Both stop with `interrupted`. Lowering the reading to one
gives the same smallest failure, `[1,1]`. A failing packet whose first
reading is zero still falls outside this search.
