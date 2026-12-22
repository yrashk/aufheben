// Shrink signed distances from the simplest in-range value.
// Probe order is observable, including failed attempts at larger examples.
const std = @import("std");
const Runner = @import("hegel.zig").Runner;
const Reducer = @This();
runner: Runner,
best: i256,
low: i256,
high: i256,
origin: i256,
sign: i256,
coarse: bool,
seen: std.AutoHashMap(i256, bool),

fn abs(x: i256) i256 {
    return @intCast(@abs(x));
}
fn rank(x: i256) i256 {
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
const Search = enum { mask, shift, pair, single };
fn testStep(s: *Reducer, mode: Search, base: i256, k: i256) !bool {
    return switch (mode) {
        .mask => k < width(base) and try s.magnitude(base & ((@as(i256, 1) << @intCast(width(base) - k)) - 1)),
        .shift => k < 128 and try s.magnitude(base >> @intCast(k)),
        .pair => 2 * k <= base and try s.magnitude(base - 2 * k),
        .single => k <= base and try s.magnitude(base - k),
    };
}
fn search(s: *Reducer, mode: Search) !void {
    const base = abs(s.best);
    var k: i256 = 1;
    while (try s.testStep(mode, base, k)) k = if (k < 5) k + 1 else 2 * k;
    if (k <= 5) return;
    var a = @divTrunc(k, 2);
    while (k - a > 1) {
        const m = a + @divTrunc(k - a, 2);
        if (try s.testStep(mode, base, m)) a = m else k = m;
    }
}
fn simplify(s: *Reducer) !void {
    _ = try s.magnitude(0);
    _ = try s.magnitude(1);
    try s.search(.mask);
    const x = abs(s.best);
    if (width(x) > 8) {
        _ = try s.magnitude(x >> @intCast(width(x) - 8));
        _ = try s.magnitude(x & 255);
    }
    while (s.best != 0) {
        const before = abs(s.best);
        try s.search(.shift);
        for ([_]i256{ 3, 5, 7, 10 }) |d| if (abs(s.best) >= d) {
            _ = try s.magnitude(@divTrunc(abs(s.best), d));
        };
        var n = abs(s.best);
        var d: i256 = 2;
        while (d <= 1000 and d * d <= n) : (d += 1) {
            const q = strip(n, d);
            if (q < n and d > 7) _ = try s.magnitude(@divTrunc(abs(s.best), d));
            n = q;
        }
        if (n > 7) _ = try s.magnitude(@divTrunc(abs(s.best), n));
        for ([_]i256{ 10, 2 }) |base| {
            const m = abs(s.best);
            if (m == 0) break;
            const pow = @divTrunc(m, strip(m, base));
            if (pow > 1 and pow < m) _ = try s.magnitude(pow);
        }
        try s.search(.pair);
        try s.search(.single);
        if (before == abs(s.best)) break;
    }
    const bits = width(s.best);
    if (bits > 8) {
        var k: i256 = 2;
        var step: i256 = 1;
        while (k < bits) : (k += step) {
            if (try s.attempt(@divTrunc(s.best, @as(i256, 1) << @intCast(bits - k)), false)) break;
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
        .simplify => try s.simplify(),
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

pub fn minimize(allocator: std.mem.Allocator, r: Runner, lo: i256, hi: i256, x: i256) !i128 {
    const origin = std.math.clamp(@as(i256, 0), lo, hi);
    const sign: i256 = if (hi < 0) -1 else 1;
    var s = Reducer{
        .runner = r,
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
