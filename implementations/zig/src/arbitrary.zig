// Use a run-scoped arena. All values, including saved mutation sources,
// share immutable limbs and remain valid until the arena is released.
const std = @import("std");
const Stream = @import("stream.zig");
const Allocator = std.mem.Allocator;
pub const Big = std.math.big.int.Managed;
const Row = [3]Big;

fn offset(a: Allocator, x: Big, d: anytype) !Big {
    var result = try Big.init(a);
    try result.addScalar(&x, d);
    return result;
}
fn diff(a: Allocator, x: Big, y: Big) !Big {
    var result = try Big.init(a);
    try result.sub(&x, &y);
    return result;
}

pub const Range = struct {
    lo: Big,
    hi: Big,
    pub fn between(x: Big, y: Big) Range {
        return if (x.order(y) == .gt) .{ .lo = y, .hi = x } else .{ .lo = x, .hi = y };
    }
    fn center(r: Range, a: Allocator) !Big {
        if (r.lo.toConst().positive) return r.lo;
        if (!r.hi.toConst().positive) return r.hi;
        return Big.initSet(a, 0);
    }
    fn draw(r: Range, a: Allocator, s: *Stream) !Big {
        if (r.lo.eql(r.hi)) return r.lo;
        const lo: ?i1096 = r.lo.toInt(i1096) catch null;
        const hi: ?i1096 = r.hi.toInt(i1096) catch null;
        if (lo != null and hi != null) return Big.initSet(a, s.wideInteger(lo.?, hi.?));
        const u = s.unit();
        const span = try diff(a, r.hi, r.lo);
        if (u < s.weights[0]) {
            const n = span.toInt(usize) catch 3;
            return switch (s.index(@as(usize, @min(3, n)) + 1)) {
                0 => r.lo,
                1 => r.hi,
                2 => offset(a, r.lo, 1),
                else => offset(a, r.hi, -1),
            };
        }
        // Only the landmark search is clipped: its pool lies within ±2^128.
        const low = lo orelse if (r.lo.toConst().positive) @as(i1096, std.math.maxInt(i1096)) else std.math.minInt(i1096);
        const high = hi orelse if (r.hi.toConst().positive) @as(i1096, std.math.maxInt(i1096)) else std.math.minInt(i1096);
        if (s.landmark(low, high, @min(128, span.bitCountAbs()), u)) |v| return Big.initSet(a, v);
        const zero = try r.center(a);
        const below = try diff(a, zero, r.lo);
        const above = try diff(a, r.hi, zero);
        const limit = if (below.order(above) == .gt) below else above;
        // The inverse CDF draws a binary64 distance. All finite results
        // fit in u1096, even if the center is thousands of bits away.
        const distance = try Big.initSet(a, s.wideMagnitude(limit.toInt(u1096) catch std.math.maxInt(u1096)));
        if (distance.order(below) != .gt and (distance.order(above) == .gt or s.word() >> 63 != 0)) return diff(a, zero, distance);
        var result = try Big.init(a);
        try result.add(&zero, &distance);
        return result;
    }
};

const Context = struct {
    pub fn hash(_: Context, row: Row) u64 {
        var h = std.hash.Wyhash.init(0);
        for (row) |v| h.update(std.mem.sliceAsBytes(v.toConst().limbs));
        return h.final();
    }
    pub fn eql(_: Context, x: Row, y: Row) bool {
        for (x, y) |a, b| if (!a.eql(b)) return false;
        return true;
    }
};
pub const Generator = struct {
    arena: Allocator,
    root: Stream,
    bounds: Range,
    budget: usize,
    dependent: bool,
    count: usize = 0,
    seen: std.HashMapUnmanaged(Row, void, Context, 80) = .{},
    source: Row = undefined,
    attempts: usize = 0,
    pub fn init(arena: Allocator, seed: u64, budget: usize, bounds: Range, dependent: bool) !Generator {
        if (bounds.lo.order(bounds.hi) == .gt or budget == 0) return error.InvalidProgram;
        return .{ .arena = arena, .root = Stream.root(seed), .budget = budget, .bounds = bounds, .dependent = dependent };
    }
    fn copy(g: *Generator) ?Row {
        while (g.attempts > 0) {
            g.attempts -= 1;
            _ = g.root.index(2);
            const i = g.root.index(3);
            const k = g.root.index(2);
            const j = k + @as(usize, @intFromBool(k >= i));
            var row = g.source;
            if (i == 2 or j == 2) {
                const r = Range.between(row[0], row[1]);
                if (!r.lo.eql(g.bounds.lo) or !r.hi.eql(g.bounds.hi)) continue;
            }
            const x = row[if (g.root.word() >> 63 != 0) @min(i, j) else @max(i, j)];
            row[i] = x;
            row[j] = x;
            if (!g.seen.contains(row)) return row;
        }
        return null;
    }
    pub fn next(g: *Generator) !?Row {
        if (g.count == g.budget) return null;
        const prefix = g.copy();
        var row: Row = undefined;
        if (g.count == 0 and g.budget > 1) {
            row = @splat(try g.bounds.center(g.arena));
        } else {
            var child = g.root.child();
            if (prefix) |values| {
                row = values;
                const r = Range.between(row[0], row[1]);
                if (row[2].order(r.lo) == .lt or row[2].order(r.hi) == .gt) row[2] = try r.center(g.arena);
            } else {
                row = @splat(try g.bounds.draw(g.arena, &child));
                if (g.dependent) {
                    row[1] = try g.bounds.draw(g.arena, &child);
                    row[2] = try Range.between(row[0], row[1]).draw(g.arena, &child);
                }
            }
        }
        g.count += 1;
        if (g.dependent) {
            try g.seen.put(g.arena, row, {});
            if (g.count >= 10 and prefix == null) {
                g.source = row;
                g.attempts = 5;
            }
        }
        return row;
    }
};
test "translated endpoints and repaired copies retain all limbs" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var base = try Big.initSet(a, 1);
    try base.shiftLeft(&base, 4096);
    var gen = try Generator.init(a, 42, 12, .{ .lo = base, .hi = try offset(a, base, 32) }, true);
    for (0..9) |_| _ = try gen.next();
    for ([_][3]u8{ .{ 17, 20, 17 }, .{ 20, 20, 20 }, .{ 17, 17, 17 } }) |expected| {
        const row = (try gen.next()).?;
        for (row, expected) |value, n| try std.testing.expectEqual(n, try (try diff(a, value, base)).toInt(u8));
    }
}

test "distance distribution saturates at binary64 maximum" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var high = try Big.initSet(a, 1);
    try high.shiftLeft(&high, 4096);
    var scalar = try Generator.init(a, 14797738000317544311, 2, .{ .lo = try Big.initSet(a, 0), .hi = high }, false);
    try std.testing.expect((try scalar.next()).?[0].eqlZero());
    const x = (try scalar.next()).?[0];
    try std.testing.expectEqual(@as(i64, 102), try x.toInt(i64));
}

const tape = @import("tape.zig");
pub const Record = struct {
    value: Big,
    blob: []const u8,
    pub fn fails(self: Record, start: Big, end: ?Big) bool {
        return self.value.order(start) != .lt and (end == null or self.value.order(end.?) != .gt);
    }
};

pub fn replay(arena: Allocator, bounds: Range, blob: []const u8) !Record {
    if (bounds.lo.order(bounds.hi) == .gt) return error.InvalidProgram;
    const x = try tape.decodeBig(arena, blob);
    if (x.order(bounds.lo) == .lt or x.order(bounds.hi) == .gt) return error.InvalidReplay;
    return .{ .value = x, .blob = try tape.encodeBig(arena, x) };
}

test "arbitrary replay normalizes redundant signs and checks bounds independently of failure" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const x = try Big.initSet(a, -129);
    const y = try Big.initSet(a, -128);
    const r = Range.between(x, y);
    const recorded = try replay(a, r, "AXicY2QAAi5mIFH//z8ABPkCjA==");
    try std.testing.expectEqualStrings("AAEAAAAACgIAAAB//w==", recorded.blob);
    try std.testing.expect(recorded.fails(x, x));
    try std.testing.expect(!recorded.fails(y, null));
    try std.testing.expectError(error.InvalidReplay, replay(a, Range.between(y, y), recorded.blob));
    try std.testing.expectError(error.BadTape, replay(a, r, "AAEAAAAACgIAAAB/"));
}

test "arbitrary replay spans signed byte boundaries beyond fixed integers" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_]usize{ 7, 63, 127, 1095, 4095 }) |bit| {
        var high = try Big.initSet(a, 1);
        try high.shiftLeft(&high, bit);
        const low = try diff(a, try Big.initSet(a, 0), high);
        for ([_]Big{ try offset(a, low, -1), low, try offset(a, high, -1), high }) |x| {
            const blob = try tape.encodeBig(a, x);
            const record = try replay(a, Range.between(x, x), blob);
            try std.testing.expect(record.value.eql(x));
            try std.testing.expectEqualStrings(blob, record.blob);
        }
    }
}
