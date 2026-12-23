// Scalar integers that exceed the small-choice representation.
const std = @import("std");
const h = @import("hegel.zig");
const Stream = @import("stream.zig");

pub const Event = struct {
    phase: h.Phase,
    value: i576,
    verdict: h.Verdict,
    accepted: bool,
};
pub const Result = struct { status: h.Status, final: ?i576 = null };
pub const Settings = struct {
    lo: i576,
    hi: i576,
    seed: u64 = 0,
    budget: usize = 32,
    suppress_filter: bool = false,
    context: ?*anyopaque = null,
    property: ?*const fn (?*anyopaque, i576) h.Verdict = null,
    observe: ?*const fn (?*anyopaque, Event) anyerror!void = null,

    fn invoke(s: Settings, phase: h.Phase, x: i576, eligible: bool) !Event {
        if (x < s.lo or x > s.hi) return error.InvalidReplay;
        const v = if (s.property) |f| f(s.context, x) else .pass;
        const e = Event{ .phase = phase, .value = x, .verdict = v, .accepted = eligible and v == .fail };
        if (s.observe) |f| try f(s.context, e);
        return e;
    }
};

// Translate one-sided intervals to signed distances with the same sign as
// the original endpoints. The narrow reducer only needs relative offsets.
pub const Probe = struct {
    settings: Settings,
    offset: i576,
    pub fn probe(p: Probe, x: i128, eligible: bool) !bool {
        return (try p.settings.invoke(.shrink, p.offset + x, eligible)).verdict == .fail;
    }
};

pub fn replay(s: Settings, blob: []const u8) !Event {
    return s.invoke(.final, try h.tape.decodeWide(blob), false);
}

pub fn check(a: std.mem.Allocator, s: Settings) !Result {
    if (s.lo > s.hi) return error.InvalidProgram;
    if (s.budget == 0) return error.InvalidBudget;
    var root = Stream.root(s.seed);
    var valid: usize = 0;
    var invalid: usize = 0;
    while (valid < s.budget) {
        const x = if (valid + invalid == 0 and s.budget > 1) std.math.clamp(@as(i576, 0), s.lo, s.hi) else blk: {
            var child = root.child();
            break :blk child.wideInteger(s.lo, s.hi);
        };
        switch ((try s.invoke(.generate, x, false)).verdict) {
            .pass => valid += 1,
            .reject, .interrupted => {
                invalid += 1;
                if (valid < 10 and invalid >= 50 and !s.suppress_filter) return .{ .status = .health_check };
                if (invalid > 458 + 100 * valid) return .{ .status = if (valid == 0) .unsatisfiable else .pass };
            },
            .fail => {
                for (0..5) |_| if ((try s.invoke(.unreported, x, false)).verdict != .fail) return error.UnstableFailure;
                const offset = if (s.lo > 0) s.lo - 1 else if (s.hi < 0) s.hi + 1 else 0;
                const lo = std.math.cast(i128, s.lo - offset) orelse return error.Unsupported;
                const hi = std.math.cast(i128, s.hi - offset) orelse return error.Unsupported;
                const probe = Probe{ .settings = s, .offset = offset };
                const best = try @import("shrink.zig").minimize(a, probe, lo, hi, @as(i128, @intCast(x - offset)));
                const final = try s.invoke(.final, offset + best, false);
                if (final.verdict != .fail) return error.DidNotReproduce;
                return .{ .status = .fail, .final = final.value };
            },
        }
    }
    return .{ .status = .pass };
}

test "wide failure offsets and changed predicates retain every signed byte" {
    const Property = struct {
        fn checkValue(_: ?*anyopaque, x: i576) h.Verdict {
            return if (x <= -(@as(i576, 1) << 511) - 10) .fail else .pass;
        }
    };
    const edge = @as(i576, 1) << 511;
    var settings = Settings{ .lo = -edge - 127, .hi = -edge, .property = Property.checkValue, .budget = 100 };
    const result = try check(std.testing.allocator, settings);
    try std.testing.expectEqual(-edge - 10, result.final.?);
    var buf: [112]u8 = undefined;
    const blob = h.tape.encodeWide(result.final.?, &buf);
    try std.testing.expectEqual(h.Verdict.fail, (try replay(settings, blob)).verdict);
    settings.property = null;
    try std.testing.expectEqual(h.Verdict.pass, (try replay(settings, blob)).verdict);
}

test "wide scalar replays signed extrema and both sides of the 17-byte seam" {
    const edge = @as(i576, 1) << 127;
    const settings = Settings{ .lo = std.math.minInt(i576), .hi = std.math.maxInt(i576) };
    var buf: [112]u8 = undefined;
    for ([_]i576{ settings.lo, -edge - 1, -edge, edge - 1, edge, settings.hi }) |x| {
        const blob = h.tape.encodeWide(x, &buf);
        try std.testing.expectEqual(x, (try replay(settings, blob)).value);
        if (x >= 0) try std.testing.expectError(error.InvalidReplay, replay(.{ .lo = -1, .hi = 1 }, blob));
    }
    try std.testing.expectEqual(h.Status.pass, (try check(std.testing.allocator, settings)).status);
}
