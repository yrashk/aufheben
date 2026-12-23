// Variable-length integer lists. Search in element space except for cuts
// through the interleaved continuation and integer choices.
const std = @import("std");
const h = @import("hegel.zig");
const Stream = @import("stream.zig");
const List = h.Prefix;
const State = @This();
const Mode = enum { reduce, inspect, probe, extension };
const empty = List{ .count = 0, .values = @splat(0) };
const Mask = [h.capacity]bool;
const none: Mask = @splat(false);
runner: h.Runner,
rng: *Stream,
best: List,
checkpoint: List,
changed: Mask = none,
seen: std.AutoHashMap(List, bool),
partials: std.ArrayList(Tape),
min: usize,
max: usize,
hi: i128,
index: usize = 0,
wins: usize = 0,

fn shorter(xs: List, n: usize) List {
    var ret = xs;
    ret.count = n;
    @memset(ret.values[n..], 0);
    return ret;
}
fn attempt(s: *State, xs: List, mode: Mode) !bool {
    if (s.wins >= 500 or xs.count < s.min) return false;
    const less = xs.count < s.best.count or (xs.count == s.best.count and std.mem.order(i128, &xs.values, &s.best.values) == .lt);
    if (!less and mode == .reduce) return false;
    const eligible = less and mode != .inspect;
    const e = try s.seen.getOrPut(xs);
    if (!e.found_existing or mode == .extension) {
        if (mode == .probe) _ = s.rng.child();
        e.value_ptr.* = try s.runner.listProbe(xs, eligible);
    }
    if (!eligible or !e.value_ptr.*) return false;
    s.best = xs;
    s.wins += 1;
    if (xs.count != s.checkpoint.count) s.changed = none else {
        for (0..xs.count) |i| if (xs.values[i] != s.checkpoint.values[i]) {
            s.changed[i] = true;
        };
    }
    return true;
}
fn put(s: *State, i: usize, x: i256, mode: Mode) !bool {
    if (x == s.best.values[i]) return true;
    if (x < 0 or x > s.hi) return false;
    var xs = s.best;
    xs.values[i] = @intCast(x);
    return s.attempt(xs, mode);
}
pub fn current(s: *State) i256 {
    return s.best.values[s.index];
}
pub fn prefix(s: *State, x: i256) !bool {
    return s.put(s.index, x, .reduce);
}
pub fn magnitude(s: *State, x: i256) !bool {
    if (!try s.prefix(x)) return false;
    try s.offset();
    return true;
}
const Move = enum { shift, two, one, subtract };
fn step(s: *State, base: List, mask: Mask, mode: Move, k: i256) !bool {
    var xs = if (mode == .subtract) base else s.best;
    for (0..xs.count) |i| if (mask[i]) {
        const v: i256 = switch (mode) {
            .shift => base.values[i] >> @intCast(@min(127, k)),
            .two => xs.values[i] - 2 * k,
            .one, .subtract => xs.values[i] - k,
        };
        if (v < 0) return false;
        xs.values[i] = @intCast(v);
    };
    return s.attempt(xs, .reduce);
}
fn search(s: *State, mask: Mask, mode: Move) !void {
    const base = s.best;
    var k: i256 = 1;
    while (try s.step(base, mask, mode, k)) k = if (k < 5) k + 1 else 2 * k;
    if (k <= 5) return;
    var lo = @divTrunc(k, 2);
    while (k - lo > 1) {
        const m = @divTrunc(k + lo, 2);
        if (try s.step(base, mask, mode, m)) lo = m else k = m;
    }
}
fn offset(s: *State) !void {
    var mask = s.changed;
    var n: usize = 0;
    for (0..s.best.count) |i| {
        if (s.best.values[i] == 0) mask[i] = false;
        if (mask[i]) n += 1;
    }
    if (n < 2) return;
    try s.search(mask, .subtract);
    s.changed = none;
    s.checkpoint = s.best;
}
fn binary(s: *State) !void {
    while (true) {
        const old = s.wins;
        for (0..s.best.count) |i| {
            s.index = i;
            try @import("shrink.zig").simplify(s);
        }
        if (old == s.wins) return;
    }
}
fn group(s: *State, mask: Mask) !void {
    var xs = s.best;
    for (0..xs.count) |i| if (mask[i]) {
        xs.values[i] = 0;
    };
    _ = try s.attempt(xs, .reduce);
    for ([_]Move{ .shift, .two, .one }) |m| try s.search(mask, m);
}
fn duplicates(s: *State) !void {
    if (s.best.count < 2) return;
    _ = try s.attempt(empty, .reduce);
    while (true) {
        const old = s.best;
        const wins = s.wins;
        for (0..old.count) |i| {
            const x = old.values[i];
            if (x == 0 or std.mem.indexOfScalar(i128, old.values[0..i], x) != null) continue;
            var mask = none;
            var n: usize = 0;
            for (i..old.count) |j| if (old.values[j] == x) {
                mask[j] = true;
                n += 1;
            };
            if (n < 2) continue;
            try s.group(mask);
            if (n >= 3 and n <= 8) {
                outer: for (i..old.count) |j| if (mask[j]) {
                    for (i..old.count) |k| if (mask[k] and s.best.values[k] != x) break :outer;
                    mask[j] = false;
                    try s.group(mask);
                    mask[j] = true;
                };
            }
        }
        if (wins == s.wins) return;
    }
}
const Tape = struct {
    a: [2 * h.capacity + 1]i128 = undefined,
    n: usize,
    fn init(xs: List) Tape {
        var t = Tape{ .n = 2 * xs.count + 1 };
        for (0..xs.count) |i| {
            t.a[2 * i] = 1;
            t.a[2 * i + 1] = xs.values[i];
        }
        t.a[t.n - 1] = 0;
        return t;
    }
    fn cut(t: Tape, i: usize, k: usize) Tape {
        var u = t;
        u.n -= k;
        @memcpy(u.a[i..u.n], t.a[i + k .. t.n]);
        return u;
    }
};
fn raw(s: *State, t: Tape) !void {
    var xs = empty;
    for (t.a[0..t.n], 0..) |v, i| {
        if (i % 2 != 0) {
            xs.values[xs.count] = v;
            xs.count += 1;
        } else if (v == 0 and xs.count >= s.min) {
            _ = try s.attempt(xs, .reduce);
            return;
        }
    }
    // Forced decisions before the minimum always continue, even if a
    // deletion moved a zero into a marker slot.
    var partial = Tape.init(xs);
    partial.n = t.n;
    if (t.n % 2 != 0) partial.a[t.n - 1] = 1;
    const path = partial.a[0..partial.n];
    var it = s.seen.keyIterator();
    while (it.next()) |key| {
        const known = Tape.init(key.*);
        if (std.mem.startsWith(i128, known.a[0..known.n], path)) return;
    }
    for (s.partials.items) |known| if (known.n > partial.n and std.mem.startsWith(i128, known.a[0..known.n], path)) return;
    try s.partials.append(partial);
    try s.runner.interrupt(xs, t.n % 2 != 0);
}
fn delete(s: *State) !void {
    while (true) {
        const old = s.wins;
        var k: usize = 0;
        var previous: ?usize = null;
        while (k < 2 * s.best.count) : (k += 1) {
            const i = k / 2;
            var xs = s.best;
            xs.count -= 1;
            std.mem.copyForwards(i128, xs.values[i..xs.count], xs.values[i + 1 .. xs.count + 1]);
            xs.values[xs.count] = 0;
            if (xs.count >= s.min) {
                _ = try s.attempt(xs, .reduce);
            } else if (previous != i) {
                previous = i;
                try s.raw(Tape.init(xs));
            }
        }
        if (s.wins == old) return;
    }
}
// Two positions repeat when a window starting at the second has
// the first as its previous occurrence. For a fixed start this is
// equivalent to finding its next occurrence at each width.
fn deleteBetweenRepeats(s: *State) !void {
    const snapshot = Tape.init(s.best);
    const markers = s.runner.p.continuation().?;
    var start = snapshot.n;
    while (start > 0) {
        start -= 1;
        var ends = std.StaticBitSet(2 * h.capacity + 1).initEmpty();
        for (1..5) |width| {
            // Matching parity keeps marker bits distinct from integers.
            var end = start + 2;
            while (end + width <= snapshot.n) : (end += 2) {
                if (!std.mem.eql(i128, snapshot.a[start..][0..width], snapshot.a[end..][0..width])) continue;
                // The nearest equal window shadows later ones even if
                // its forced flags make this particular cut ineligible.
                for (0..width) |k| {
                    if ((start + k) % 2 == 0 and markers.forced((start + k) / 2) != markers.forced((end + k) / 2)) break;
                } else ends.set(end);
                break;
            }
        }
        // Different widths can propose the same endpoints. Try each
        // once in reverse order, against the most recent accepted tape.
        var cuts = ends.iterator(.{ .direction = .reverse });
        while (cuts.next()) |end| {
            const live = Tape.init(s.best);
            if (end <= live.n) try s.raw(live.cut(start, end - start));
        }
    }
}

fn chunks(s: *State) !void {
    var t = Tape.init(s.best);
    for ([_]usize{ 5, 4, 3, 2, 1 }) |k| {
        var i: usize = 0;
        while (i + k <= t.n) : (i += 1) try s.raw(t.cut(i, k));
    }
    var k: usize = @min(8, t.n - 1);
    while (k > 0) : (k -= 1) {
        var i = t.n - k;
        while (i > 0) {
            i -= 1;
            var u = t.cut(i, k);
            try s.raw(u);
            if (i > 0 and u.a[i - 1] != 0) {
                u.a[i - 1] -= 1;
                try s.raw(u);
            }
        }
    }
    try s.deleteBetweenRepeats();
    t = Tape.init(s.best);
    k = t.n;
    while (k > 0) : (k /= 2) {
        var i: usize = 0;
        while (i + k <= t.n) {
            if (t.a[i] == 0) {
                i += 1;
                continue;
            }
            const forced = (i + k == t.n and s.best.count == s.max) or (i + i % 2 < 2 * s.min and i % 2 < k);
            if (!forced) {
                var u = t;
                @memset(u.a[i .. i + k], 0);
                try s.raw(u);
            }
            i += k;
        }
    }
}
fn two(s: *State, i: usize, x: i128, j: usize, y: i256) !bool {
    if (y > s.hi) return false;
    var xs = s.best;
    xs.values[i] = x;
    xs.values[j] = @intCast(y);
    return s.attempt(xs, .reduce);
}
fn extendCut(s: *State, xs: List) !void {
    var t = Tape.init(xs);
    t.a[t.n - 1] = 1;
    for (0..3) |_| try s.raw(t);
}
fn transfer(s: *State) !void {
    const n = s.best.count;
    var total: i256 = 0;
    for (s.best.values[0..n]) |v| total += v;
    const coordinated = total > s.hi;
    while (true) {
        const old = s.wins;
        var gap: usize = 1;
        while (gap < @min(n, 8)) : (gap += 1) {
            var i = n - gap;
            while (i > 0) {
                i -= 1;
                const j = i + gap;
                const sum = @as(i256, s.best.values[i]) + s.best.values[j];
                if (try s.two(i, 0, j, sum) or !coordinated) continue;
                var lo: i128 = 0;
                var hi = s.best.values[i];
                while (hi - lo > 1) {
                    const m = lo + @divTrunc(hi - lo, 2);
                    if (try s.two(i, m, j, sum - m)) hi = m else lo = m;
                }
            }
        }
        if (old == s.wins) break;
    }
}
fn lowerTogether(s: *State) !void {
    const n = s.best.count;
    if (n == 0) return;
    var total: i256 = 0;
    for (s.best.values[0..n]) |v| total += v;
    if (total <= s.hi) {
        if (n > 1 and n < s.max and try s.attempt(shorter(s.best, n - 1), .reduce)) return;
        for (1..n) |i| if (try s.attempt(shorter(s.best, i), .reduce)) return;
        const a = s.best.values[n - 1];
        if (a == 0) return;
        for ([_]i128{ 0, a - 1 }, 0..) |v, k| {
            if (k == 1 and v == 0) break;
            var xs = s.best;
            xs.values[n - 1] = v;
            _ = try s.attempt(xs, .reduce);
            if (n < s.max) try s.extendCut(xs);
        }
        return;
    }
    for (0..n) |i| for (i + 1..@min(n, i + 4)) |j| {
        var mask = none;
        mask[i] = true;
        mask[j] = true;
        try s.search(mask, .subtract);
    };
    if (n < s.max and try s.attempt(shorter(s.best, n - 1), .reduce)) return;
    for (1..4) |gap| for (0..n) |i| {
        if (gap == 1 and try s.attempt(shorter(s.best, i), .reduce)) return;
        const a = s.best.values[i];
        if (a == 0) continue;
        outer: for ([_]i128{ 0, a - 1 }, 0..) |v, id| {
            if (id == 1 and v == 0) break;
            var xs = s.best;
            xs.values[i] = v;
            if (gap == 2) {
                if (i + 1 >= n) continue;
                const b: i256 = s.best.values[i + 1];
                for ([_]i256{ 1, 2, 4 }) |d| if (try s.two(i, v, i + 1, b + d)) continue :outer;
                var k: i128 = 1;
                while (k <= @min(128, s.hi)) : (k *= 2) {
                    _ = try s.two(i, v, i + 1, k - 1);
                    _ = try s.two(i, v, i + 1, k);
                }
                _ = try s.two(i, v, i + 1, s.hi);
            } else {
                if (gap == 1) _ = try s.attempt(xs, .reduce);
                const size = i + @as(usize, if (gap == 1) 1 else 2);
                if (size < n and try s.attempt(shorter(xs, size), .reduce)) return;
                if (size == n and n < s.max) try s.extendCut(xs);
            }
        }
    };
}
fn probe(s: *State) !void {
    for (0..s.best.count) |i| {
        _ = try s.put(i, @as(i256, s.best.values[i]) + 1, .probe);
        _ = try s.put(i, s.hi, .probe);
    }
    if (s.best.count > 0 and s.best.count < s.max) {
        var r = s.rng.child();
        var xs = s.best;
        while (true) {
            xs.values[xs.count] = r.integer(0, s.hi);
            xs.count += 1;
            if (xs.count == s.max or !r.continueCollection(s.runner.p.continuation().?.p)) {
                _ = try s.attempt(xs, .extension);
                break;
            }
            if (xs.count == s.best.count + 8) {
                try s.runner.interrupt(xs, true);
                break;
            }
        }
    }
    for (0..s.best.count) |i| for (1..6) |d| {
        const x: i256 = s.best.values[i];
        _ = try s.put(i, x + d, .inspect);
        _ = try s.put(i, x - d, .inspect);
    };
}
fn simplifyList(s: *State) !void {
    if (s.min != 0) _ = try s.attempt(.{ .count = s.min, .values = @splat(0) }, .reduce);
    while (true) {
        const old = s.wins;
        for (0..s.best.count) |i| _ = try s.put(i, 0, .reduce);
        if (s.wins == old) break;
    }
}
fn reorder(s: *State) !void {
    if (s.best.count > 1) {
        var xs = s.best;
        std.mem.sort(i128, xs.values[0..xs.count], {}, std.sort.asc(i128));
        _ = try s.attempt(xs, .reduce);
    }
}
fn deleteBlocks(s: *State) !void {
    if (s.best.count > 1) try s.chunks();
}
fn bisect(s: *State) !void {
    while (true) {
        const old = s.wins;
        for (0..s.best.count) |i| {
            var lo: i128 = 0;
            var hi = s.best.values[i];
            while (hi - lo > 1) {
                const m = lo + @divTrunc(hi - lo, 2);
                if (try s.put(i, m, .reduce)) hi = m else lo = m;
            }
        }
        if (old == s.wins) break;
    }
}

const Pass = struct {
    step: *const fn (*State) anyerror!void,
    priority: enum { deletion, improvement, idle } = .idle,

    fn earlier(_: void, a: Pass, b: Pass) bool {
        return @intFromEnum(a.priority) < @intFromEnum(b.priority);
    }
};

fn run(s: *State) !void {
    for (0..s.best.count) |i| if (s.best.values[i] <= 10) {
        _ = try s.put(i, 0, .inspect);
    };
    var passes = [_]Pass{
        .{ .step = delete },        .{ .step = duplicates },   .{ .step = simplifyList },
        .{ .step = reorder },       .{ .step = deleteBlocks }, .{ .step = binary },
        .{ .step = bisect },        .{ .step = offset },       .{ .step = transfer },
        .{ .step = lowerTogether }, .{ .step = probe },
    };
    while (true) {
        const original = s.wins;
        for (&passes) |*pass| {
            const size = s.best.count;
            const before = s.wins;
            try pass.step(s);
            pass.priority = if (s.best.count < size) .deletion else if (s.wins > before) .improvement else .idle;
        }
        if (original == s.wins) break;
        // Stable sort keeps the last sweep's order within each priority.
        std.mem.sort(Pass, &passes, {}, Pass.earlier);
    }
}
pub fn minimize(a: std.mem.Allocator, r: h.Runner, rng: *Stream, xs: List) !List {
    var s = State{ .runner = r, .rng = rng, .best = xs, .checkpoint = xs, .min = r.p.minimum, .max = r.p.maximum, .hi = r.p.bounds.hi, .seen = std.AutoHashMap(List, bool).init(a), .partials = std.ArrayList(Tape).init(a) };
    defer s.seen.deinit();
    defer s.partials.deinit();
    try s.seen.put(xs, true);
    try s.run();
    return s.best;
}
