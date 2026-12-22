// Scalar property runner. All mutable state belongs to a single check.
const std = @import("std");
const Stream = @import("stream.zig");
pub const Kind = enum { boolean, weighted, integer, dependent, affine };
pub const Verdict = enum { pass, reject, fail };
pub const Phase = enum { generate, unreported, shrink, final };
pub const Range = struct {
    lo: i128,
    hi: i128,
    fn center(self: Range) i128 {
        return std.math.clamp(@as(i128, 0), self.lo, self.hi);
    }
    fn valid(self: Range, x: i128) bool {
        return x >= self.lo and x <= self.hi;
    }
};
pub const Program = struct {
    kind: Kind,
    bounds: Range = .{ .lo = 0, .hi = 1 },
    p: f64 = 0.5,
    scale: i128 = 1,
    offset: i128 = 0,
    multiple_of: i128 = 1,
    even_only: bool = false,
    suppress_filter: bool = false,
    fail_at: ?i128 = null,
    fail_through: ?i128 = null,

    pub fn isBool(self: Program) bool {
        return self.kind == .boolean or self.kind == .weighted;
    }
    pub fn validate(self: Program) !void {
        if (self.bounds.lo > self.bounds.hi or self.multiple_of <= 0 or self.p < 0 or self.p > 1) return error.InvalidProgram;
        for ([_]i128{ self.bounds.lo, self.bounds.hi }) |x| _ = try self.transform(x);
    }
    fn transform(self: Program, x: i128) !i128 {
        return std.math.cast(i128, @as(i256, x) * self.scale + self.offset) orelse error.Unsupported;
    }
    fn verdict(self: Program, x: i128) Verdict {
        if (self.even_only and @rem(x, 2) != 0 or @rem(x, self.multiple_of) != 0) return .reject;
        if (self.fail_at) |a| if (x >= a and x <= (self.fail_through orelse x)) return .fail;
        return .pass;
    }
};
pub const Values = [3]i128;
pub const Event = struct {
    phase: Phase,
    verdict: Verdict,
    values: Values,
    draws: Values,
    bounds: [3]Range,
    count: usize,
    accepted: bool = false,
};
pub const Status = enum { pass, fail, health_check, unsatisfiable };
pub const Result = struct { status: Status, final: ?Event = null };
pub const Settings = struct {
    seed: u64,
    budget: usize = 32,
    // Receives the actual drawn values, including affine transformations.
    property: ?*const fn ([]const i128) Verdict = null,
    context: ?*anyopaque = null,
    observe: ?*const fn (?*anyopaque, Event) anyerror!void = null,
};

pub const Runner = struct {
    p: Program,
    settings: Settings,
    fn invoke(self: Runner, phase: Phase, child: ?*Stream, prefix: ?Values, eligible: bool) !Event {
        const p = self.p;
        var e = Event{ .phase = phase, .verdict = .pass, .values = .{ 0, 0, 0 }, .draws = .{ 0, 0, 0 }, .bounds = .{ p.bounds, p.bounds, p.bounds }, .count = if (p.kind == .dependent) 3 else 1 };
        for (0..e.count) |i| {
            if (i == 2) e.bounds[i] = .{ .lo = @min(e.values[0], e.values[1]), .hi = @max(e.values[0], e.values[1]) };
            const b = e.bounds[i];
            var x = if (prefix) |t| t[i] else if (p.isBool()) @as(i128, @intFromBool(if (child) |s| s.boolean(p.p) else p.p == 1)) else if (child) |s| s.integer(b.lo, b.hi) else b.center();
            if (!b.valid(x)) {
                if (phase != .generate or i != 2) return error.InvalidReplay;
                x = b.center();
            }
            e.values[i] = x;
            e.draws[i] = try p.transform(x);
        }
        e.verdict = if (self.settings.property) |f| f(e.draws[0..e.count]) else p.verdict(e.draws[0]);
        e.accepted = eligible and e.verdict == .fail;
        if (self.settings.observe) |observe| try observe(self.settings.context, e);
        return e;
    }
    pub fn probe(self: Runner, x: i128, eligible: bool) anyerror!bool {
        return (try self.invoke(.shrink, null, .{ x, 0, 0 }, eligible)).verdict == .fail;
    }
};

pub fn replay(p: Program, settings: Settings, values: Values) !Event {
    try p.validate();
    const r = Runner{ .p = p, .settings = settings };
    const e = try r.invoke(.final, null, values, false);
    if (e.verdict != .fail) return error.DidNotReproduce;
    return e;
}

pub fn check(allocator: std.mem.Allocator, p: Program, settings: Settings) !Result {
    try p.validate();
    if (settings.budget == 0) return error.InvalidBudget;
    const r = Runner{ .p = p, .settings = settings };
    var root = Stream.root(settings.seed);
    var valid: usize = 0;
    var invalid: usize = 0;
    var seen = std.AutoHashMap(Values, void).init(allocator);
    defer seen.deinit();
    var source: Event = undefined;
    var remaining: usize = 0;
    while (valid < settings.budget) {
        var prefix: ?Values = null;
        while (remaining > 0) {
            remaining -= 1;
            _ = root.word();
            const i = root.index(3);
            const k = root.index(2);
            const j = k + @as(usize, @intFromBool(k >= i));
            if (!std.meta.eql(source.bounds[i], source.bounds[j])) continue;
            var t = source.values;
            const x = t[if (root.word() >> 63 != 0) @min(i, j) else @max(i, j)];
            t[i] = x;
            t[j] = x;
            if (!seen.contains(t)) {
                prefix = t;
                break;
            }
        }
        var child = if (valid + invalid == 0 and settings.budget > 1) null else @as(?Stream, root.child());
        const e = try r.invoke(.generate, if (child) |*s| s else null, prefix, false);
        switch (e.verdict) {
            .pass => {
                valid += 1;
                if (e.count == 3) {
                    try seen.put(e.values, {});
                    if (valid >= 10 and prefix == null) {
                        source = e;
                        remaining = 5;
                    }
                }
            },
            .reject => {
                invalid += 1;
                if (valid < 10 and invalid >= 50 and !p.suppress_filter) return .{ .status = .health_check };
                if (invalid > 458 + 100 * valid) return .{ .status = if (valid == 0) .unsatisfiable else .pass };
            },
            .fail => {
                if (e.count != 1 or p.isBool()) return error.Unsupported;
                for (0..5) |_| if ((try r.invoke(.unreported, null, e.values, false)).verdict != .fail) return error.UnstableFailure;
                const best = try @import("shrink.zig").minimize(allocator, r, p.bounds.lo, p.bounds.hi, e.values[0]);
                return .{ .status = .fail, .final = try replay(p, settings, .{ best, 0, 0 }) };
            },
        }
    }
    return .{ .status = .pass };
}

pub const tape = @import("tape.zig");
pub fn replayBlob(p: Program, settings: Settings, blob: []const u8) !Event {
    if (p.kind == .dependent or p.isBool()) return error.Unsupported;
    return replay(p, settings, .{ try tape.decode(blob), 0, 0 });
}

const testing = std.testing;
test "dependent copies stay in the new interval, stale replays do not" {
    const Observer = struct {
        count: usize = 0,
        last: Values = .{ 0, 0, 0 },
        fn observe(ctx: ?*anyopaque, e: Event) !void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            try testing.expectEqual(@min(e.values[0], e.values[1]), e.bounds[2].lo);
            try testing.expectEqual(@max(e.values[0], e.values[1]), e.bounds[2].hi);
            try testing.expect(e.bounds[2].valid(e.values[2]));
            self.last = e.draws;
            self.count += 1;
        }
    };
    var state = Observer{};
    const p = Program{ .kind = .dependent };
    const opts = Settings{ .seed = 15755400384264957320, .budget = 11, .context = &state, .observe = Observer.observe };
    try testing.expectEqual(Status.pass, (try check(testing.allocator, p, opts)).status);
    try testing.expectEqual(11, state.count);
    try testing.expectEqual(Values{ 1, 1, 1 }, state.last);
    try testing.expectError(error.InvalidReplay, replay(p, opts, .{ 0, 0, 1 }));
    _ = try check(testing.allocator, .{ .kind = .dependent, .bounds = .{ .lo = -256, .hi = 258 } }, .{ .seed = 387, .budget = 300, .context = &state, .observe = Observer.observe });
}

test "reject, shrink and reproduce the least even counterexample" {
    const property = struct {
        fn even(xs: []const i128) Verdict {
            if (@rem(xs[0], 2) != 0) return .reject;
            return if (xs[0] >= 17) .fail else .pass;
        }
    }.even;
    const p = Program{ .kind = .integer, .bounds = .{ .lo = 0, .hi = 255 } };
    const opts = Settings{ .seed = 7, .budget = 128, .property = property };
    const result = try check(testing.allocator, p, opts);
    try testing.expectEqual(Status.fail, result.status);
    try testing.expectEqual(18, result.final.?.draws[0]);
    var buf: [40]u8 = undefined;
    const blob = tape.encode(result.final.?.values[0], &buf);
    const e = try replayBlob(p, opts, blob);
    try testing.expectEqual(18, e.draws[0]);
    try testing.expectError(error.DidNotReproduce, replayBlob(p, .{ .seed = 0 }, blob));
}

test "the compressed signed edge is lossless" {
    var buf: [40]u8 = undefined;
    const blob = tape.encode(-(@as(i128, 1) << 63), &buf);
    try testing.expectEqualStrings("AXicY2QAAi4OBjhoAAABhgCU", blob);
    try testing.expectEqual(-(@as(i128, 1) << 63), try tape.decode(blob));
    for ([_]i128{ 0, 1, -1, 127, 128, -129, -128, std.math.maxInt(i128), std.math.minInt(i128) }) |x| try testing.expectEqual(x, try tape.decode(tape.encode(x, &buf)));
}

test "probability endpoints consume no choice entropy" {
    var rng = Stream.root(17);
    const before = rng.state;
    try testing.expect(!rng.boolean(0));
    try testing.expect(rng.boolean(1));
    try testing.expectEqual(before, rng.state);
}

test "unsatisfiable and health checks are distinct" {
    var p = Program{ .kind = .integer, .bounds = .{ .lo = 1, .hi = 1 }, .even_only = true };
    try testing.expectEqual(Status.health_check, (try check(testing.allocator, p, .{ .seed = 0 })).status);
    p.suppress_filter = true;
    try testing.expectEqual(Status.unsatisfiable, (try check(testing.allocator, p, .{ .seed = 0 })).status);
}

test "full signed range, edge plateaus and minimum signed distance" {
    const lo = std.math.minInt(i128);
    const hi = std.math.maxInt(i128);
    var root = Stream.root(12);
    for (0..128) |_| {
        var rng = root.child();
        _ = rng.integer(lo, hi);
        try testing.expect(rng.integer(lo, lo + 256) <= lo + 256);
        try testing.expect(rng.integer(hi - 256, hi) >= hi - 256);
    }
    const p = Program{ .kind = .integer, .bounds = .{ .lo = lo, .hi = lo + 1 }, .fail_at = lo, .fail_through = lo };
    const result = try check(testing.allocator, p, .{ .seed = 6596078925197153421, .budget = 64 });
    try testing.expectEqual(lo, result.final.?.draws[0]);
    const full = Runner{ .p = .{ .kind = .integer, .bounds = .{ .lo = lo, .hi = hi }, .fail_at = lo, .fail_through = lo }, .settings = .{ .seed = 1 } };
    try testing.expectEqual(lo, try @import("shrink.zig").minimize(testing.allocator, full, lo, hi, lo));
}
