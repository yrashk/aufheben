// Count-prefixed integer tapes. The prefix length includes the count itself.
// Port of the native Go reducer in implementations/go/counted.go.
const std = @import("std");
const h = @import("hegel.zig");
const Stream = @import("stream.zig");
const Self = @This();

const Row = struct {
    len: usize,
    xs: [h.capacity]usize = @splat(0),

    fn blank(n: usize) Row {
        return (Row{ .len = n + 1 }).set(0, n);
    }
    fn head(n: usize) Row {
        return (Row{ .len = 1 }).set(0, n);
    }
    fn set(row: Row, i: usize, v: usize) Row {
        var r = row;
        r.xs[i] = v;
        return r;
    }
    fn cut(row: Row, n: usize) Row {
        var r = blank(n);
        @memcpy(r.xs[1 .. n + 1], row.xs[1 .. n + 1]);
        return r;
    }
    fn prefix(row: *const Row) h.Prefix {
        var p = h.Prefix{ .count = row.len, .values = @splat(0) };
        for (row.xs[0..row.len], 0..) |x, i| p.values[i] = x;
        return p;
    }
    fn frequency(row: *const Row, x: usize) usize {
        return std.mem.count(usize, row.xs[0..row.len], &.{x});
    }
    fn replace(row: Row, start: usize, old: usize, new: usize) Row {
        var r = row;
        for (r.xs[start..r.len]) |*x| {
            if (x.* == old) x.* = new;
        }
        return r;
    }
};

runner: h.Runner,
root: *Stream,
hi: usize,
initial: Row,
best: Row,
known: std.AutoHashMap(Row, void),

pub fn minimize(a: std.mem.Allocator, runner: h.Runner, root: *Stream, initial: h.Event) !h.Prefix {
    var row = Row{ .len = initial.count };
    for (initial.values[0..initial.count], 0..) |x, i| row.xs[i] = @intCast(x);
    var d = Self{ .runner = runner, .root = root, .hi = @intCast(runner.p.bounds.hi), .initial = row, .best = row, .known = std.AutoHashMap(Row, void).init(a) };
    defer d.known.deinit();
    try d.run();
    return d.best.prefix();
}
fn bound(d: *Self, n: usize) usize {
    return @intCast(d.runner.p.elementBound(n));
}

// A continuation always consumes a child stream, even on a complete tape.
// Diagnostics can improve the minimum without reporting an accepted step.
const Result = struct { row: Row, failed: bool };
fn probe(d: *Self, input: Row, extra: usize, eligible: bool) !Result {
    var r = input;
    if (extra > 0) {
        var rng = d.root.child();
        const stop = @min(input.len + extra, input.xs[0] + 1);
        while (r.len < stop) : (r.len += 1) r.xs[r.len] = @intCast(rng.integer(0, d.bound(r.xs[0])));
    }
    const failed = try d.runner.countProbe(r.prefix(), eligible);
    if (failed and std.mem.order(usize, r.xs[0..r.len], d.best.xs[0..d.best.len]) == .lt) d.best = r;
    return .{ .row = r, .failed = failed };
}
fn mark(d: *Self, r: Row) !bool {
    return !(try d.known.getOrPut(r)).found_existing;
}
fn attempt(d: *Self, r: Row, eligible: bool) !void {
    if (try d.mark(r)) _ = try d.probe(r, 0, eligible);
}
fn run(d: *Self) !void {
    const init = d.initial;
    const n = init.xs[0];
    if (n > 10) {
        for (init.xs[0..init.len], 0..) |v, i| {
            if (v > 0 and v <= 10) _ = try d.probe(init.set(i, 0), 0, false);
        }
        var current = init;
        for (init.xs[0..init.len]) |v| {
            if (v == 0 or current.frequency(v) < 2) continue;
            if (v == n) break;
            current = current.replace(1, v, 0);
            _ = try d.probe(current, 0, true);
        }
    }
    if (n == 0 or (try d.probe(Row.head(0), 0, n > 10)).failed) {
        for (0..if (n > 10) @as(usize, 2) else 1) |_| {
            if (d.hi > 0) _ = try d.probe(Row.head(1), 16, false);
            if (d.hi > 1) _ = try d.probe(Row.head(d.hi), 16, false);
            for (0..6) |_| {
                var k: usize = 2;
                while (k < @min(6, d.hi)) : (k += 1) {
                    if (k != n) _ = try d.probe(Row.head(k), 0, false);
                }
            }
        }
        return;
    }
    if (d.hi > 10) return error.Unsupported;
    // One truncation and three independent continuations per shorter length.
    var prior: [40]Row = undefined;
    var len: usize = 0;
    var k: usize = 1;
    while (k < n) : (k += 1) {
        prior[len] = init.cut(k);
        len += 1;
        if ((try d.probe(prior[len - 1], 0, true)).failed) break;
        for (0..3) |_| {
            prior[len] = (try d.probe(Row.head(k), 16, false)).row;
            len += 1;
        }
    }
    const row = init.cut(k);
    const lim = d.bound(k);
    switch (k) {
        1 => {
            _ = try d.mark(row);
            if (row.xs[1] != 0) _ = try d.probe(Row.blank(1), 0, false);
            if (d.best.xs[1] > 1) {
                const x = row.xs[1];
                if (x != n) {
                    for (0..2) |_| _ = try d.probe(Row.head(x), 0, false);
                }
                try d.attempt(Row.blank(1).set(1, 1), true);
            }
        },
        2 => {
            for (prior[0..len]) |r| {
                if (r.xs[0] == 1) _ = try d.mark(r);
            }
            const a = row.xs[1];
            const b = row.xs[2];
            if (a != 0) _ = try d.probe(row.set(1, 0), 0, false);
            if (b != 0) _ = try d.probe(row.set(2, 0), 0, false);
            if (a == 2 and lim >= 1) try d.attempt(Row.blank(1).set(1, 1), false);
            if (a * b != 0) _ = try d.probe(Row.blank(2), 0, true);
            for ([_]usize{ 0, 1, 2, 4, 3, 7, 8, lim }) |v| {
                if (v <= lim) try d.attempt(Row.blank(1).set(1, v), false);
            }
            _ = try d.mark(row.set(2, 0));
            _ = try d.mark(row.set(1, 0));
        },
        else => {
            for (prior[0..len]) |r| _ = try d.mark(r);
            _ = try d.mark(init);
            try d.groups(row, k, lim);
        },
    }
    try d.sweep(k, lim);
}
fn groups(d: *Self, row: Row, k: usize, lim: usize) !void {
    var current = row;
    for (1..k + 1) |i| try d.attempt(row.set(i, 0), false);
    // Coalesce repeated choices, including the count when it repeats.
    while (true) {
        const before = current;
        for (before.xs[0..before.len], 0..) |v, i| {
            if (v == 0 or (v == k and i > 0) or current.frequency(v) < 2) continue;
            if (v == k) {
                for ([_]usize{ k / 2, k - 2, k - 1 }) |n| try d.attempt(current.cut(n).replace(1, k, n), false);
                if (current.frequency(v) < 3) continue;
            }
            current = current.replace(1, v, 0);
            try d.attempt(current, true);
        }
        if (std.mem.eql(usize, &before.xs, &current.xs)) break;
    }
    for (1..k + 1) |i| {
        current = current.set(i, 0);
        try d.attempt(current, true);
    }
    for (@max(1, k -| 8)..k) |i| {
        const p = (Row{ .len = i + 1 }).set(0, k - 1);
        var it = d.known.keyIterator();
        while (it.next()) |r| {
            if (r.len >= p.len and std.mem.eql(usize, r.xs[0..p.len], p.xs[0..p.len])) break;
        } else try d.attempt(p, false);
    }
    const masked = k - std.math.floorPowerOfTwo(usize, k);
    for ([_]usize{ 1, masked, k / 2, k / 3, k / 5, k / 7, k / 10, k - 2, k - 1 }) |n| {
        if (n > 0) try d.attempt(Row.blank(n), false);
    }
    for (0..@min(8, k)) |i| {
        var n = k / 2;
        while (n < k) : (n = @max(n + 1, (n + k) / 2)) {
            if (i == 0) try d.attempt(Row.blank(n), false) else if (i <= n and k - n <= lim) try d.attempt(Row.blank(n).set(i, k - n), false);
        }
    }
    for (1..@min(4, k)) |i| {
        for ([_]usize{ 2, 4, 3, 7, 8, lim }) |v| {
            if (v <= lim) try d.attempt(Row.blank(k - 1).set(i, v), false);
        }
    }
}
fn elements(d: *Self, k: usize, vs: []const usize, extra: usize) !void {
    for (1..k + 1) |i| {
        for (vs) |v| {
            const r = Row.blank(k).set(i, v);
            if (try d.mark(r)) _ = try d.probe(r, extra, false);
        }
    }
}
fn sweep(d: *Self, k: usize, lim: usize) !void {
    // Keep the reduced reading when an empty or zero reading passes.
    const base = d.best;
    const floor = if (k == 1) base.xs[1] else 0;
    const changed = !std.mem.eql(usize, d.initial.xs[1 .. k + 1], base.xs[1 .. k + 1]);
    const small = [_]usize{ 1, 2, 3, 4, 5, 6 };
    for (0..if (changed) @as(usize, 2) else 1) |_| {
        if (k < d.hi) _ = try d.probe(base.set(0, k + 1), 16, false);
        if (k + 1 < d.hi) _ = try d.probe(base.set(0, d.hi), 16, false);
        try d.elements(k, &.{ @min(lim, floor + 1), lim }, 16);
        for (0..6) |_| {
            for (1..6) |delta| {
                const n = k + delta;
                if (n <= d.hi) {
                    if (delta != 1 and n != d.hi and (n != d.initial.xs[0] or changed)) _ = try d.probe(base.set(0, n), 0, false);
                    if (d.bound(n) != lim) {
                        for (0..5) |_| _ = try d.probe(Row.head(n), k, false);
                    }
                }
                if (k >= 3 and k > delta) try d.attempt(Row.blank(k - delta), false);
            }
            try d.elements(k, small[floor..@min(floor + 5, lim)], 0);
        }
    }
}
