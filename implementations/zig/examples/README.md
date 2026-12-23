# More examples

## Native properties

The build exposes a module named `hegel`. A property receives the values drawn in one case and can pass, reject or fail. This example shrinks to 18.

`Settings.observe` can inspect generated, confirmation, shrink and final calls. An event's `count` limits its arrays. `values` holds the underlying choices and `draws` includes any affine transformation. Booleans use zero and one in the Zig API. The adapter emits JSON booleans and tagged decimal integers from magnitude 2^63 onward.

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
[regression test](../src/hegel.zig) repeats this experiment with 32-bit
endpoints and checks the exact bytes saved after the last reading drops out.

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

## Mixed primitive tuples

The mixed path expects one typed choice per primitive field. It excludes
empty text alphabets, nested mixed structures and general float shrinking.
