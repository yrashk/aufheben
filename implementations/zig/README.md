# Native Zig scalar engine

Build with Zig 0.14.1. From this directory run

```sh
zig build
zig build test
zig-out/bin/worker ../../fixtures
```

Without a path, the worker reads a JSON request per line. It uses a fresh arena for every program. The verifier compares every supported trace and result, then invokes each failure independently using the fixture's blob. On x86_64 Linux, eleven native tests passed. The verifier matched 537 runs, 17,830 callbacks and 134 independent replays, skipping 202 unsupported runs.

## Native properties

The build exposes a module named `hegel`. A property receives the values drawn in one case and can pass, reject or fail. This example shrinks to 18.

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

A program with `.kind = .tuple` accepts up to 64 scalar programs in
`.parts`. The native callback receives a sample index for `.sample` and the
configured `.offset` for `.constant`. The JSON worker resolves the sample
index against the supplied values. Constants occupy draw slots without
adding choice nodes. A passing all-constant tuple terminates immediately.
Singleton integer ranges and samples still record a choice.

The [mixed tuple campaign](../../properties/README.md#zig-mixed-tuples-and-empty-tapes)
checks repeated integers, affine copies, booleans and mixed samples.
The fixed-size `Values` array now has 64 slots. Use `event.count` for the
active length and `h.scalar(x)` to prepare a single replay value.

## Bounded lists

Use `.kind = .list`, `.minimum` and `.maximum` for lists up to 64
elements. Set `.bounds` for an integer list or provide one scalar
element program in `.parts`. The callback receives exactly the elements
drawn. The observer also receives continuation metadata for variable
lengths. Fixed lengths have no continuation choices. Mutation tracks the
element count so a short list and a longer zero-padded list stay distinct.

The [generation checks](../../properties/README.md#zig-bounded-lists)
exercise integers, booleans and sampled values. The worker skips failure
thresholds on lists. Scalar failure replay is still available.

## Limits

Supported programs cover ordinary and weighted booleans, signed i128 integer ranges, affine transforms with i128 outputs, rejection, filter suppression, exhaustion, and dependent integer triples. The worker limits budgets to 100,000. General multi-choice shrinking, arbitrary precision beyond i128, nested tuples, list shrinking and replay, unique collections, floating-point generators, text, state machines, database and search are open. Matching finite traces does not establish full conformance.

See the [implementation notes](NATIVE.md) for source provenance.
