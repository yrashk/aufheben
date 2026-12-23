// Shrink signed distances from the simplest in-range value.
// Probe order is observable, including failed attempts at larger examples.
const std = @import("std");
const Runner = @import("hegel.zig").Runner;
const Reducer = @This();
runner: union(enum) {
    narrow: Runner,
    wide: @import("wide.zig").Probe,
    fn probe(self: @This(), x: i128, eligible: bool) anyerror!bool {
        return switch (self) {
            .narrow => |r| r.probe(x, eligible),
            .wide => |r| r.probe(x, eligible),
        };
    }
},
best: i256,
low: i256,
high: i256,
origin: i256,
sign: i256,
coarse: bool,
seen: std.AutoHashMap(i256, bool),

pub fn abs(x: i256) i256 {
    return @intCast(@abs(x));
}
pub fn rank(x: i256) i256 {
    return 2 * abs(x) - @as(i256, @intFromBool(x > 0));
}
fn width(x: i256) i256 {
    return 256 - @clz(@abs(x));
}
fn strip(n: i256, d: i256) i256 {
    var q = n;
    while (q > 0 and @rem(q, d) == 0) q = @divTrunc(q, d);
    return q;
}

fn attempt(s: *Reducer, x: i256, probe: bool) !bool {
    if (x == s.best) return true;
    const lower = rank(x) < rank(s.best);
    if (x < s.low or x > s.high or (!lower and !probe)) return false;
    const entry = try s.seen.getOrPut(x);
    if (!entry.found_existing) entry.value_ptr.* = try s.runner.probe(@intCast(s.origin + s.sign * x), lower and !(s.coarse and x == 0));
    const win = lower and entry.value_ptr.*;
    if (win) s.best = x;
    return win;
}
fn magnitude(s: *Reducer, x: i256) !bool {
    return try s.attempt(x, false) or (x > 0 and try s.attempt(-x, false));
}
fn neighbor(s: *Reducer, x: i256, d: i256) !void {
    const paired = @min(-s.low, s.high);
    const idx = if (abs(x) <= paired) rank(x) else abs(x) + paired;
    const j = idx + d;
    if (j < 0 or j > s.high - s.low) return;
    const n = if (j > 2 * paired) (if (s.high > -s.low) j - paired else paired - j) else if (@rem(j, 2) == 1) @divTrunc(j, 2) + 1 else -@divTrunc(j, 2);
    _ = try s.attempt(n, true);
}
fn binary(s: *Reducer) !void {
    if (s.sign < 0) return;
    var a: i256 = 0;
    var b = s.best;
    while (b - a > 1) {
        const m = a + @divTrunc(b - a, 2);
        if (try s.attempt(m, false)) b = m else a = m;
    }
}
fn current(s: *Reducer) i256 {
    return s.best;
}
fn prefix(s: *Reducer, x: i256) !bool {
    return s.attempt(x, false);
}
// Both scalar and coordinated pair reductions order their magnitude probes this way.
const Search = enum { mask, shift, pair, single };
fn testStep(s: anytype, mode: Search, base: i256, k: i256) !bool {
    return switch (mode) {
        .mask => k < width(base) and try s.magnitude(base & ((@as(i256, 1) << @intCast(width(base) - k)) - 1)),
        .shift => k < 128 and try s.magnitude(base >> @intCast(k)),
        .pair => 2 * k <= base and try s.magnitude(base - 2 * k),
        .single => k <= base and try s.magnitude(base - k),
    };
}
fn search(s: anytype, mode: Search) !void {
    const base = abs(s.current());
    var k: i256 = 1;
    while (try testStep(s, mode, base, k)) k = if (k < 5) k + 1 else 2 * k;
    if (k <= 5) return;
    var a = @divTrunc(k, 2);
    while (k - a > 1) {
        const m = a + @divTrunc(k - a, 2);
        if (try testStep(s, mode, base, m)) a = m else k = m;
    }
}
pub fn simplify(s: anytype) !void {
    _ = try s.magnitude(0);
    _ = try s.magnitude(1);
    try search(s, .mask);
    const x = abs(s.current());
    if (width(x) > 8) {
        _ = try s.magnitude(x >> @intCast(width(x) - 8));
        _ = try s.magnitude(x & 255);
    }
    while (s.current() != 0) {
        const before = abs(s.current());
        try search(s, .shift);
        for ([_]i256{ 3, 5, 7, 10 }) |d| if (abs(s.current()) >= d) {
            _ = try s.magnitude(@divTrunc(abs(s.current()), d));
        };
        var n = abs(s.current());
        var d: i256 = 2;
        while (d <= 1000 and d * d <= n) : (d += 1) {
            const q = strip(n, d);
            if (q < n and d > 7) _ = try s.magnitude(@divTrunc(abs(s.current()), d));
            n = q;
        }
        if (n > 7) _ = try s.magnitude(@divTrunc(abs(s.current()), n));
        for ([_]i256{ 10, 2 }) |base| {
            const m = abs(s.current());
            if (m == 0) break;
            const pow = @divTrunc(m, strip(m, base));
            if (pow > 1 and pow < m) _ = try s.magnitude(pow);
        }
        try search(s, .pair);
        try search(s, .single);
        if (before == abs(s.current())) break;
    }
    const bits = width(s.current());
    if (bits > 8) {
        var k: i256 = 2;
        var step: i256 = 1;
        while (k < bits) : (k += step) {
            if (try s.prefix(@divTrunc(s.current(), @as(i256, 1) << @intCast(bits - k)))) break;
            if (k >= 8 and (k & (k - 1)) == 0) step = @divTrunc(k, 2);
        }
    }
}

const Pass = enum { zero, sign, simplify, binary, adjacent, bounds, neighbors };
fn runPass(s: *Reducer, pass: Pass) !void {
    switch (pass) {
        .zero => _ = try s.attempt(0, false),
        .sign => if (s.best < 0) {
            _ = try s.attempt(-s.best, false);
        },
        .simplify => try simplify(s),
        .binary => try s.binary(),
        .adjacent => {
            const x = s.best;
            try s.binary();
            const y = if (x > 0) x - 1 else x + 1;
            if (s.best == x and x != 0 and !s.seen.contains(y)) try s.seen.put(y, try s.runner.probe(@intCast(s.origin + s.sign * y), false));
        },
        .bounds => {
            try s.neighbor(s.best, 1);
            _ = try s.attempt(if (s.high > -s.low) s.high else s.low, true);
        },
        .neighbors => {
            const x = s.best;
            for (1..6) |i| {
                try s.neighbor(x, i);
                try s.neighbor(x, -@as(i256, i));
            }
        },
    }
}

pub fn minimize(allocator: std.mem.Allocator, r: anytype, lo: i256, hi: i256, x: i256) !i128 {
    const origin = std.math.clamp(@as(i256, 0), lo, hi);
    const sign: i256 = if (hi < 0) -1 else 1;
    var s = Reducer{
        .runner = if (@TypeOf(r) == Runner) .{ .narrow = r } else .{ .wide = r },
        .origin = origin,
        .sign = sign,
        .best = sign * (x - origin),
        .low = if (sign < 0) 0 else lo - origin,
        .high = if (sign < 0) hi - lo else hi - origin,
        .seen = std.AutoHashMap(i256, bool).init(allocator),
        .coarse = lo == 0 and x <= 10,
    };
    defer s.seen.deinit();
    try s.seen.put(s.best, true);
    var order = [_]Pass{ .zero, .sign, .simplify, .binary, .adjacent, .bounds, .neighbors };
    while (true) {
        var wins: usize = 0;
        var idle: [order.len]Pass = undefined;
        var count: usize = 0;
        for (order) |pass| {
            const start = s.best;
            while (true) {
                const before = s.best;
                try s.runPass(pass);
                if (s.best == before or pass == .neighbors) break;
            }
            if (s.best != start) {
                order[wins] = pass;
                wins += 1;
            } else {
                idle[count] = pass;
                count += 1;
            }
        }
        if (wins == 0) return @intCast(origin + sign * s.best);
        @memcpy(order[wins..], idle[0..count]);
    }
}

// Joint reduction over two nonnegative integer choices. A witness can
// move between fields while preserving its sum, so the cache keys are pairs.
const Pair = [2]i256;
const Mode = enum { reduce, inspect, probe };
const Pairs = struct {
    runner: Runner,
    best: Pair,
    hi: i256,
    checkpoint: Pair,
    changed: [2]bool = .{ false, false },
    index: usize = 0,
    improvements: usize = 0,
    seen: std.AutoHashMap(Pair, bool),

    fn attempt(s: *Pairs, x: Pair, mode: Mode) !bool {
        if (s.improvements >= 500) return false;
        for (x) |n| if (n < 0 or n > s.hi) return false;
        const lower = std.mem.order(i256, &x, &s.best) == .lt;
        if (!lower and mode == .reduce) return false;
        const eligible = lower and mode != .inspect;
        const entry = try s.seen.getOrPut(x);
        if (!entry.found_existing) entry.value_ptr.* = try s.runner.pairProbe(&x, eligible);
        if (!eligible or !entry.value_ptr.*) return false;
        s.best = x;
        s.improvements += 1;
        for (0..2) |i| s.changed[i] = s.changed[i] or x[i] != s.checkpoint[i];
        return true;
    }
    fn put(s: *Pairs, i: usize, n: i256, mode: Mode) !bool {
        if (s.best[i] == n) return true;
        var x = s.best;
        x[i] = n;
        return s.attempt(x, mode);
    }
    fn current(s: *Pairs) i256 {
        return s.best[s.index];
    }
    fn prefix(s: *Pairs, x: i256) !bool {
        return s.put(s.index, x, .reduce);
    }
    fn magnitude(s: *Pairs, x: i256) !bool {
        if (!try s.prefix(x)) return false;
        try s.offset();
        return true;
    }
    const Joint = enum { subtract, shift, two, one };
    fn jointStep(s: *Pairs, mode: Joint, base: Pair, k: i256) !bool {
        return switch (mode) {
            .subtract => k <= @min(base[0], base[1]) and try s.attempt(.{ base[0] - k, base[1] - k }, .reduce),
            .shift => k < 128 and try s.attempt(@splat(base[0] >> @intCast(k)), .reduce),
            .two => s.attempt(@splat(s.best[0] - 2 * k), .reduce),
            .one => s.attempt(@splat(s.best[0] - k), .reduce),
        };
    }
    fn joint(s: *Pairs, mode: Joint) !void {
        const base = s.best;
        var k: i256 = 1;
        while (try s.jointStep(mode, base, k)) k = if (k < 5) k + 1 else 2 * k;
        if (k <= 5) return;
        var a = @divTrunc(k, 2);
        while (k - a > 1) {
            const m = @divTrunc(a + k, 2);
            if (try s.jointStep(mode, base, m)) a = m else k = m;
        }
    }
    fn offset(s: *Pairs) !void {
        if (s.changed[0] and s.changed[1] and s.best[0] > 0 and s.best[1] > 0) {
            try s.joint(.subtract);
            s.changed = .{ false, false };
            s.checkpoint = s.best;
        }
    }
    fn binary(s: *Pairs) !void {
        while (true) {
            const before = s.best;
            for (0..2) |i| {
                s.index = i;
                try simplify(s);
            }
            if (std.meta.eql(before, s.best)) break;
        }
    }
    fn redistribute(s: *Pairs) !void {
        while (true) {
            const before = s.best;
            const total = before[0] + before[1];
            if (try s.attempt(.{ 0, total }, .reduce)) continue;
            var lo: i256 = 0;
            var hi = before[0];
            while (hi - lo > 1) {
                const m = @divTrunc(lo + hi, 2);
                if (try s.attempt(.{ m, total - m }, .reduce)) hi = m else lo = m;
            }
            if (std.meta.eql(before, s.best)) break;
        }
        try s.joint(.subtract);
        const a = s.best[0];
        const b = s.best[1];
        if (a == 0) return;
        outer: for ([_]i256{ 0, a - 1 }) |x| {
            _ = try s.attempt(.{ x, b }, .reduce);
            for ([_]i256{ 1, 2, 4 }) |k| if (try s.attempt(.{ x, b + k }, .reduce)) continue :outer;
            var k: i256 = 1;
            while (k <= @min(s.hi, 128)) : (k *= 2) {
                _ = try s.attempt(.{ x, k - 1 }, .reduce);
                _ = try s.attempt(.{ x, k }, .reduce);
            }
            _ = try s.attempt(.{ x, s.hi }, .reduce);
        }
    }
    fn run(s: *Pairs) !void {
        for (0..2) |i| if (s.best[i] <= 10) {
            _ = try s.put(i, 0, .inspect);
        };
        _ = try s.attempt(.{ 0, 0 }, .reduce);
        var early = false;
        while (true) {
            const original = s.best;
            if (early) try s.binary();
            while (s.best[0] == s.best[1] and s.best[0] != 0) {
                const old = s.best;
                _ = try s.attempt(.{ 0, 0 }, .reduce);
                try s.joint(.shift);
                try s.joint(.two);
                try s.joint(.one);
                if (std.meta.eql(old, s.best)) break;
            }
            for (0..2) |i| _ = try s.put(i, 0, .reduce);
            if (try s.attempt(.{ s.best[1], s.best[0] }, .reduce)) {
                for (0..2) |i| _ = try s.put(i, 0, .reduce);
            }
            // Deletion interrupts twice unless this prefix is already known.
            const tail = s.best[1];
            if (s.improvements >= 500) break;
            var keys = s.seen.keyIterator();
            while (keys.next()) |key| {
                if (key[0] == tail) break;
            } else {
                for (0..2) |_| _ = try s.runner.pairProbe(&.{tail}, false);
            }
            const before = s.best;
            if (!early) try s.binary();
            early = !std.meta.eql(before, s.best);
            for (0..2) |i| {
                var lo: i256 = 0;
                var hi = s.best[i];
                while (hi - lo > 1) {
                    const m = @divTrunc(lo + hi, 2);
                    if (try s.put(i, m, .reduce)) hi = m else lo = m;
                }
            }
            try s.offset();
            try s.redistribute();
            for (0..2) |i| {
                _ = try s.put(i, s.best[i] + 1, .probe);
                _ = try s.put(i, s.hi, .probe);
            }
            for (0..2) |i| {
                const x = s.best[i];
                for (1..6) |d| {
                    _ = try s.put(i, x + d, .inspect);
                    _ = try s.put(i, x - @as(i256, d), .inspect);
                }
            }
            if (std.meta.eql(original, s.best)) break;
        }
    }
};

pub fn minimizePair(allocator: std.mem.Allocator, r: Runner, hi: i128, x: [2]i128) ![2]i128 {
    const best = Pair{ x[0], x[1] };
    var s = Pairs{ .runner = r, .best = best, .hi = hi, .checkpoint = best, .seen = std.AutoHashMap(Pair, bool).init(allocator) };
    defer s.seen.deinit();
    try s.seen.put(best, true);
    try s.run();
    return .{ @intCast(s.best[0]), @intCast(s.best[1]) };
}
