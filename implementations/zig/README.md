# Zig

<!-- manual:2 -->

A byte has 256 possible values. Split one into two four-bit fields and test whether recombining them recovers the original.

## Set up

Use Zig 0.14.1. The test command below imports the local `hegel` module directly. Start at the repository root.

```sh
cd implementations/zig
zig version
```

## Write a property

Create `byte.zig`.

```zig
const std = @import("std");
const h = @import("hegel");

fn roundTrip(xs: []const i128) h.Verdict {
    const x = xs[0];
    const high = x >> 4;
    const low = x & 15;
    return if ((high << 4) | low == x) .pass else .fail;
}

test "byte round trip" {
    const p = h.Program{ .kind = .integer, .bounds = .{ .lo = 0, .hi = 255 } };
    const opts = h.Settings{ .seed = 7, .budget = 64, .property = roundTrip };
    // The property receives this integer as the first element of its input slice.
    const result = try h.check(std.testing.allocator, p, opts);
    try std.testing.expect(result.status == .pass);
}
```

The integer program supplies one value per case in `xs[0]`. A mask of 15 keeps the lowest four bits. The callback compares the reconstructed byte with the draw.

## Run it

```sh
zig test --dep hegel -Mroot=byte.zig -Mhegel=src/hegel.zig
```

Zig finishes with `All 1 tests passed.`

## See it fail

Replace `x & 15` with `x & 14` and rerun. The mask now drops the last bit, so the value 1 turns into 0. Restore the mask of 15.

## Try it yourself

Add a check that `high` and `low` both lie between 0 and 15. Return `.fail` if either field exceeds four bits.

## Test a function

Create `pages.zig`. A printer fits eight labels on a sheet. Check that it uses enough sheets without leaving a whole sheet unused.

```zig
const std = @import("std");
const h = @import("hegel");

fn sheets(labels: i128) i128 {
    return @divTrunc(labels + 7, 8);
}

fn fits(xs: []const i128) h.Verdict {
    const spare = sheets(xs[0]) * 8 - xs[0];
    return if (spare >= 0 and spare < 8) .pass else .fail;
}

test "sheets for labels" {
    const p = h.Program{ .kind = .integer, .bounds = .{ .lo = 1, .hi = 80 } };
    const opts = h.Settings{ .seed = 17, .budget = 64, .property = fits };
    // Inspect the returned status separately from errors raised by try.
    const result = try h.check(std.testing.allocator, p, opts);
    if (result.final) |event| {
        std.debug.print("labels = {d}\n", .{event.draws[0]});
    }
    try std.testing.expect(result.status == .pass);
}
```

```sh
zig test --dep hegel -Mroot=pages.zig -Mhegel=src/hegel.zig
```

Expect `All 1 tests passed.` Remove `+ 7` and rerun. One label now gets zero sheets, so the test prints the failure before the assertion. Restore `+ 7`.

## What could still pass?

Eight labels fill a sheet exactly. Add fixed cases for seven, eight and nine. Also check whether an empty print job should allocate a blank sheet before extending the generator down to zero.

## Repeat a failure

Keep seed 17, budget 64 and the same bounds to repeat the search. To replay just the failing integer, declare `var buf: [40]u8 = undefined;` inside the `if` block and add `_ = try h.replayBlob(p, opts, h.tape.encode(event.values[0], &buf));`. This single-value encoder only covers one integer.
