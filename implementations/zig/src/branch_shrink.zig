// Shrink one or two integers without flattening the parent tape. Each
// structural deletion reports how far through the child plan it got.
const std = @import("std");
const b = @import("branches.zig");
const scalar = @import("shrink.zig");
const abs = scalar.abs;
const rank = scalar.rank;
const Pair = [2]i256;
const Cache = std.AutoHashMap(Pair, bool);
const Reducer = @This();

const Axis = struct {
    origin: i1096 = 0,
    sign: i256 = 1,
    lo: i256 = 0,
    hi: i256 = 0,
    fn init(step: b.Step) !Axis {
        if (step.op != .int) return error.Unsupported;
        const span = @as(i1112, step.hi) - step.lo;
        if (span > std.math.maxInt(i128)) return error.Unsupported;
        const origin = std.math.clamp(@as(i1096, 0), step.lo, step.hi);
        if (step.hi < 0) return .{ .origin = origin, .sign = -1, .hi = @intCast(span) };
        return .{ .origin = origin, .lo = @intCast(step.lo - origin), .hi = @intCast(step.hi - origin) };
    }
    fn value(a: Axis, x: i256) i1096 {
        return a.origin + a.sign * x;
    }
    fn position(a: Axis, x: i256) i256 {
        const paired = @min(-a.lo, a.hi);
        return if (abs(x) <= paired) rank(x) else abs(x) + paired;
    }
    fn at(a: Axis, j: i256) i256 {
        const paired = @min(-a.lo, a.hi);
        if (j > 2 * paired) return if (a.hi > -a.lo) j - paired else paired - j;
        return if (@rem(j, 2) == 1) @divTrunc(j + 1, 2) else -@divTrunc(j, 2);
    }
};

settings: b.Settings,
depth: usize,
n: usize,
axes: [2]Axis = .{ .{}, .{} },
best: Pair = .{ 0, 0 },
checkpoint: Pair = .{ 0, 0 },
changed: [2]bool = .{ false, false },
index: usize = 0,
siblings: bool,
seen: Cache,

fn values(s: *const Reducer, p: Pair) [2]i1096 {
    return .{ s.axes[0].value(p[0]), s.axes[1].value(p[1]) };
}
fn cut(s: *Reducer, depth: usize, count: usize, consumed: usize) !void {
    const xs = s.values(s.best);
    for (0..count) |_| try s.settings.cut(depth, xs[0..consumed]);
}
const Mode = enum { reduce, probe, retry, inspect };
fn attempt(s: *Reducer, p: Pair, mode: Mode) !bool {
    for (p, s.axes) |x, a| if (x < a.lo or x > a.hi) return false;
    const lower = rank(p[0]) < rank(s.best[0]) or (p[0] == s.best[0] and rank(p[1]) < rank(s.best[1]));
    if (!lower and mode == .reduce) return false;
    const entry = try s.seen.getOrPut(p);
    const eligible = lower and mode != .inspect;
    if (!entry.found_existing or mode == .retry) {
        const xs = s.values(p);
        entry.value_ptr.* = try s.settings.invoke(.shrink, xs[0..s.n], eligible) == .fail;
    }
    if (!eligible or !entry.value_ptr.*) return false;
    s.best = p;
    for (0..2) |i| s.changed[i] = s.changed[i] or s.checkpoint[i] != p[i];
    return true;
}
fn put(s: *Reducer, x: i256, mode: Mode) !bool {
    if (x == s.current()) return true;
    var p = s.best;
    p[s.index] = x;
    return s.attempt(p, mode);
}
pub fn current(s: *Reducer) i256 {
    return s.best[s.index];
}
pub fn prefix(s: *Reducer, x: i256) !bool {
    return s.put(x, .reduce);
}
pub fn magnitude(s: *Reducer, x: i256) !bool {
    if (try s.prefix(x) or (x > 0 and try s.prefix(-x))) {
        if (s.n == 2 and !s.siblings) try s.offset();
        return true;
    }
    return false;
}
fn bisect(s: *Reducer) !void {
    if (s.axes[s.index].sign < 0) return;
    var lo: i256 = 0;
    var hi = s.current();
    while (hi - lo > 1) {
        const m = @divTrunc(lo + hi, 2);
        if (try s.prefix(m)) hi = m else lo = m;
    }
}
fn direction(x: i256) i256 {
    return if (x < 0) -1 else 1;
}
const Move = enum { offset, invert, together, shift, double, single };
fn jointStep(s: *Reducer, mode: Move, base: Pair, k: i256) !bool {
    const x = base[0];
    const y = base[1];
    const d = direction(x);
    switch (mode) {
        .offset, .invert => {
            if (k > @min(abs(x), abs(y))) return false;
            const sign: i256 = if (mode == .invert) -1 else 1;
            return s.attempt(.{ sign * (x - d * k), sign * (y - direction(y) * k) }, .reduce);
        },
        .together => return k <= abs(x) and try s.attempt(.{ x - d * k, y - d * k }, .reduce),
        .shift => return k < 128 and try s.attempt(@splat(d * (abs(x) >> @intCast(k))), .reduce),
        .double, .single => return s.attempt(@splat(s.best[0] - d * k * @as(i256, if (mode == .double) 2 else 1)), .reduce),
    }
}
fn joint(s: *Reducer, mode: Move, base: Pair) !void {
    var k: i256 = 1;
    while (try s.jointStep(mode, base, k)) k = if (k < 5) k + 1 else k * 2;
    if (k <= 5) return;
    var lo = @divTrunc(k, 2);
    while (k - lo > 1) {
        const m = @divTrunc(lo + k, 2);
        if (try s.jointStep(mode, base, m)) lo = m else k = m;
    }
}
fn offset(s: *Reducer) !void {
    if (!s.changed[0] or !s.changed[1] or s.best[0] == 0 or s.best[1] == 0) return;
    const base = s.best;
    try s.joint(.offset, base);
    if (s.axes[0].lo < 0) try s.joint(.invert, base);
    s.changed = .{ false, false };
    s.checkpoint = s.best;
}
fn transfer(s: *Reducer) !void {
    while (true) {
        const x = s.best[0];
        const sum = x + s.best[1];
        if (x == 0 or try s.attempt(.{ 0, sum }, .reduce)) return;
        var lo: i256 = 0;
        var hi = abs(x);
        while (hi - lo > 1) {
            const m = @divTrunc(lo + hi, 2);
            const v = m * direction(x);
            if (try s.attempt(.{ v, sum - v }, .reduce)) hi = m else lo = m;
        }
        if (s.best[0] == x) return;
    }
}
fn bump(s: *Reducer) !void {
    const a = s.axes[0];
    const c = s.axes[1];
    const x = s.best[0];
    const y = s.best[1];
    const j = a.position(x);
    if (j == 0) return;
    if (x < 0) _ = try s.attempt(.{ -x, -y }, .reduce);
    const limit = c.hi - c.lo;
    for ([2]i256{ 0, a.at(j - 1) }) |first| {
        _ = try s.attempt(.{ first, y }, .reduce);
        _ = try s.attempt(.{ first, 0 }, .reduce);
        for ([3]i256{ 1, 2, 4 }) |k| {
            const pos = c.position(y) + k;
            if (pos <= limit and try s.attempt(.{ first, c.at(pos) }, .reduce)) break;
        } else {
            var k: i256 = 1;
            while (k <= @min(128, limit)) : (k *= 2) {
                _ = try s.attempt(.{ first, c.at(k - 1) }, .reduce);
                _ = try s.attempt(.{ first, c.at(k) }, .reduce);
            }
            _ = try s.attempt(.{ first, c.at(limit) }, .reduce);
        }
        if (j == 1) break;
    }
}
fn deletions(s: *Reducer) !void {
    // Deleting the first slot replays its donor against the first domain.
    const a = s.axes[0];
    const donor = if (s.best[1] > a.hi) @min(1, a.hi) else s.best[1];
    const partial = [1]i1096{a.value(donor)};
    try s.cut(s.depth, 1, 0);
    try s.settings.cut(s.depth, &partial);
    try s.cut(s.depth, 1, 1);
    try s.cut(s.depth, 7, 0);
    try s.settings.cut(s.depth, &partial);
}

const Pass = enum { duplicates, trivial, reorder, delete, zero, signs, simplify, bisect, adjacent, offset, transfer, together, bump, bounds, neighbors };
const pair_order = [_]Pass{ .duplicates, .trivial, .reorder, .delete, .zero, .signs, .simplify, .bisect, .offset, .transfer, .together, .bump, .bounds, .neighbors };
const scalar_order = [_]Pass{ .zero, .delete, .signs, .simplify, .bisect, .adjacent, .bounds, .neighbors };
fn runPass(s: *Reducer, pass: Pass, pair: bool) !void {
    const start = s.best;
    const x = start[0];
    const y = start[1];
    switch (pass) {
        .duplicates => if (x == y and x != 0) {
            _ = try s.attempt(.{ 0, 0 }, .reduce);
            const base = s.best;
            try s.joint(.shift, base);
            if (s.best[0] != 0) try s.joint(.double, base);
            if (s.best[0] != 0) try s.joint(.single, base);
        },
        .reorder => if (rank(y) < rank(x)) {
            if (x <= s.axes[1].hi) {
                _ = try s.attempt(.{ y, x }, .reduce);
            } else {
                // Primitive and public generator spans each try the repair.
                for (0..2) |_| if (try s.attempt(.{ y, @min(1, s.axes[1].hi) }, .retry)) break;
            }
        },
        .delete => if (pair) {
            try s.deletions();
        } else try s.cut(s.depth, 9, s.index),
        .offset => try s.offset(),
        .transfer => try s.transfer(),
        .together => try s.joint(.together, start),
        .bump => try s.bump(),
        else => {
            if (pair and pass == .zero) _ = try s.attempt(.{ 0, 0 }, .reduce);
            const first = if (pair) 0 else s.index;
            const end = if (pair) 2 else s.index + 1;
            for (first..end) |i| {
                s.index = i;
                const a = s.axes[i];
                const anchor = s.current();
                const limit = a.hi - a.lo;
                const pos = a.position(anchor);
                switch (pass) {
                    .trivial, .zero => _ = try s.prefix(0),
                    .signs => {
                        if (pair) _ = try s.prefix(0);
                        if (s.current() < 0) _ = try s.prefix(-s.current());
                    },
                    .simplify => try scalar.simplify(s),
                    .bisect => try s.bisect(),
                    .adjacent => {
                        try s.bisect();
                        if (anchor != 0 and anchor == s.current()) _ = try s.put(anchor - direction(anchor), .inspect);
                    },
                    .bounds => {
                        if (pos < limit) _ = try s.put(a.at(pos + 1), .probe);
                        _ = try s.put(a.at(limit), .probe);
                    },
                    .neighbors => for (1..6) |d| {
                        if (pos + d <= limit) _ = try s.put(a.at(pos + d), .probe);
                        if (pos >= d) _ = try s.put(a.at(pos - @as(i256, d)), .probe);
                    },
                    else => unreachable,
                }
            }
        },
    }
}
fn passes(s: *Reducer, comptime pair: bool) !void {
    var order = if (pair) pair_order else scalar_order;
    while (true) {
        var idle: [order.len]Pass = undefined;
        var wins: usize = 0;
        var count: usize = 0;
        for (order) |pass| {
            const start = s.best;
            while (true) {
                const before = s.best;
                try s.runPass(pass, pair);
                if (std.meta.eql(s.best, before)) break;
                if (pair and pass != .trivial and pass != .duplicates and pass != .simplify and pass != .bisect) break;
                if (pass == .neighbors) break;
            }
            if (std.meta.eql(start, s.best)) {
                idle[count] = pass;
                count += 1;
            } else {
                order[wins] = pass;
                wins += 1;
            }
        }
        if (wins == 0) return;
        @memcpy(order[wins..], idle[0..count]);
    }
}
fn structural(s: *Reducer, level: usize) !void {
    if (level > 0) try s.cut(level, 9, 0);
    try s.cut(level + 1, 1, 0);
}
fn descend(s: *Reducer, level: usize) anyerror!void {
    if (level == s.depth) {
        if (s.n == 1) try s.passes(false) else try s.passes(true);
        return;
    }
    try s.structural(level);
    const start = s.best;
    while (true) {
        const old = s.best;
        try s.descend(level + 1);
        if (std.meta.eql(old, s.best)) break;
    }
    if (!std.meta.eql(s.best, start)) {
        try s.descend(level + 1);
        try s.structural(level);
    }
}
fn siblingCuts(s: *Reducer, i: usize, first: bool) !void {
    const j = 1 - i;
    const a = s.axes[i];
    const x = a.value(s.best[i]);
    const y = s.axes[j].value(s.best[j]);
    const low = @min(a.value(a.lo), a.value(a.hi));
    const high = @max(a.value(a.lo), a.value(a.hi));
    var donor = y;
    if (first and (y < low or y > high)) {
        donor = if (s.best[j] == 0 or a.lo == a.hi) a.origin else a.value(if (a.hi > 0) 1 else -1);
    }
    var it = s.seen.keyIterator();
    while (it.next()) |key| {
        if (a.value(key[i]) == donor) break;
    } else try s.cut(1, 2, 0);
    if (x == y) try s.cut(2, 1, 0);
    try s.cut(2, 1, 0);
    try s.cut(2, 1, i);
    try s.cut(2, 1, j);
}
fn visitSiblings(s: *Reducer, i: usize) !void {
    for ([2]usize{ i, 1 - i }) |k| {
        s.index = k;
        try s.passes(false);
    }
}

pub fn reduce(a: std.mem.Allocator, p: *const b.Plan, settings: b.Settings, xs: []i1096) !void {
    const depth = p.steps.len - xs.len;
    if (depth == 0 or xs.len == 0 or xs.len > 2) return error.Unsupported;
    const steps = p.steps[depth..];
    const siblings = depth == 2 and xs.len == 2 and p.steps[1].source == 0 and steps[0].source + steps[1].source == 3;
    var s = Reducer{ .settings = settings, .depth = depth, .siblings = siblings, .n = xs.len, .seen = Cache.init(a) };
    defer s.seen.deinit();
    for (p.steps[0..depth], 0..) |step, i| if (step.op != .clone or (!siblings and step.source != i)) return error.Unsupported;
    for (steps, 0..) |step, i| {
        if (!siblings and step.source != depth) return error.Unsupported;
        const axis = try Axis.init(step);
        s.axes[i] = axis;
        s.best[i] = axis.sign * @as(i256, @intCast(xs[i] - axis.origin));
    }
    s.checkpoint = s.best;
    try s.seen.put(s.best, true);
    if (siblings) {
        const i = steps[0].source - 1;
        try s.siblingCuts(i, true);
        while (true) {
            const old = s.best;
            try s.visitSiblings(i);
            if (std.meta.eql(s.best, old)) break;
        }
        if (!std.meta.eql(s.best, s.checkpoint)) {
            try s.visitSiblings(i);
            try s.siblingCuts(i, false);
        }
    } else {
        if (xs.len == 2) {
            const left = s.axes[0];
            const right = s.axes[1];
            if (left.origin != right.origin or left.sign != right.sign or left.lo != right.lo or
                (left.hi != right.hi and (left.lo != 0 or left.origin != 0 or left.sign < 0))) return error.Unsupported;
        }
        try s.descend(0);
    }
    const draws = s.values(s.best);
    @memcpy(xs, draws[0..xs.len]);
}
