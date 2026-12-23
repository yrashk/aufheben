// Draws follow execution order. Each stream owns the tape of its immediate
// children, so observations and replay traverse a different order.
const std = @import("std");
const Stream = @import("stream.zig");
const h = @import("hegel.zig");
const tape = h.tape;
const Allocator = std.mem.Allocator;
pub const capacity = 128;
pub const Step = struct {
    op: enum { clone, int, boolean },
    source: usize = 0,
    lo: i1096 = 0,
    hi: i1096 = 1,
};
pub const Event = struct {
    phase: h.Phase,
    verdict: h.Verdict,
    draws: []const i1096,
    accepted: bool = false,
    // Number of children opened before a partial replay stopped.
    children: usize = capacity,
};
pub const Settings = struct {
    seed: u64 = 0,
    budget: usize = 32,
    shrink: bool = false,
    suppress_filter: bool = false,
    context: ?*anyopaque = null,
    property: ?*const fn (?*anyopaque, []const i1096) h.Verdict = null,
    observe: ?*const fn (?*anyopaque, Event) anyerror!void = null,
    pub fn invoke(s: Settings, phase: h.Phase, draws: []const i1096, eligible: bool) !h.Verdict {
        const v = if (s.property) |p| p(s.context, draws) else .pass;
        if (s.observe) |o| try o(s.context, .{ .phase = phase, .verdict = v, .draws = draws, .accepted = eligible and v == .fail });
        return v;
    }
    pub fn cut(s: Settings, children: usize, draws: []const i1096) !void {
        if (s.observe) |o| try o(s.context, .{ .phase = .shrink, .verdict = .interrupted, .children = children, .draws = draws });
    }
};
pub const Result = struct { status: h.Status, blob: ?[]const u8 = null };
const Group = struct { indexes: [capacity]usize = undefined, len: usize = 0 };
pub const Plan = struct {
    steps: []const Step,
    // A clone points to a stream, other steps point to callback positions.
    slot: [capacity]usize = undefined,
    draw_step: [capacity]usize = undefined,
    counts: [capacity + 1]usize = @splat(0),
    draws: usize = 0,
    groups: [2]Group = .{ .{}, .{} },
    group_count: usize = 0,

    pub fn init(steps: []const Step) !Plan {
        if (steps.len > capacity) return error.TooManySteps;
        var p = Plan{ .steps = steps };
        var depth: [capacity + 1]usize = @splat(0);
        var streams: usize = 1;
        for (steps, 0..) |step, i| {
            if (step.source >= streams) return error.MissingStream;
            p.counts[step.source] += 1;
            if (step.op == .clone) {
                depth[streams] = depth[step.source] + 1;
                if (depth[streams] > 100) return error.TooDeep;
                p.slot[i] = streams;
                streams += 1;
                continue;
            }
            if (step.lo > step.hi) return error.InvalidBounds;
            p.slot[i] = p.draws;
            p.draw_step[p.draws] = i;
            if (step.source == 0) {
                var j: usize = 0;
                if (p.groups[0].len > 0 and steps[p.draw_step[p.groups[0].indexes[0]]].op != step.op) j = 1;
                const g = &p.groups[j];
                g.indexes[g.len] = p.draws;
                g.len += 1;
            }
            p.draws += 1;
        }
        for (0..2) |j| if (p.groups[j].len > 1) {
            p.groups[p.group_count] = p.groups[j];
            p.group_count += 1;
        };
        return p;
    }
    fn sample(p: *const Plan, root: ?Stream, xs: []i1096) void {
        var streams: [capacity + 1]Stream = undefined;
        if (root) |r| streams[0] = r;
        for (p.steps, 0..) |step, k| {
            const s = &streams[step.source];
            const i = p.slot[k];
            switch (step.op) {
                .clone => if (root != null) {
                    streams[i] = s.fork();
                },
                .boolean => xs[i] = @intFromBool(root != null and s.boolean(0.5)),
                .int => xs[i] = if (root != null) s.wideInteger(step.lo, step.hi) else std.math.clamp(@as(i1096, 0), step.lo, step.hi),
            }
        }
    }
    fn copy(p: *const Plan, rng: *Stream, source: []const i1096, xs: []i1096) bool {
        // Public generator and primitive spans are distinct donors.
        const g = &p.groups[rng.index(2 * p.group_count) / 2];
        const i = rng.index(g.len);
        const j = rng.index(g.len - 1);
        const a = g.indexes[i];
        const b = g.indexes[j + @as(usize, @intFromBool(j >= i))];
        const x = &p.steps[p.draw_step[a]];
        const y = &p.steps[p.draw_step[b]];
        if (x.lo != y.lo or x.hi != y.hi) return false;
        @memcpy(xs, source);
        if ((rng.word() >> 63 == 1) == (a < b)) xs[b] = source[a] else xs[a] = source[b];
        return true;
    }
    fn write(p: *const Plan, id: usize, xs: []const i1096, dest: []u8) usize {
        std.mem.writeInt(u32, dest[0..4], @intCast(p.counts[id]), .little);
        var pos: usize = 4;
        for (p.steps, 0..) |step, k| {
            if (step.source != id) continue;
            const i = p.slot[k];
            switch (step.op) {
                .clone => {
                    dest[pos] = 5;
                    pos += 1;
                    pos += p.write(i, xs, dest[pos..]);
                },
                .boolean => {
                    dest[pos..][0..2].* = .{ 1, @intCast(xs[i]) };
                    pos += 2;
                },
                .int => pos += tape.putWide(dest[pos..], xs[i]),
            }
        }
        return pos;
    }
    pub fn encode(p: *const Plan, xs: []const i1096, output: *tape.Buffer) []const u8 {
        var data: tape.Buffer = undefined;
        data[0] = 0;
        const len = p.write(0, xs, data[1..]);
        return tape.finish(&data, 1 + len, output);
    }
    fn consume(p: *const Plan, id: usize, depth: usize, data: *[]const u8, xs: []i1096) anyerror!void {
        const n = try tape.length(data);
        if (n < p.counts[id]) return error.InvalidReplay;
        for (p.steps, 0..) |step, k| {
            if (step.source != id) continue;
            const i = p.slot[k];
            const tag = (try tape.take(data, 1))[0];
            switch (step.op) {
                .clone => {
                    if (tag != 5) return error.InvalidReplay;
                    try p.consume(i, depth + 1, data, xs);
                },
                .boolean => {
                    if (tag != 1) return error.InvalidReplay;
                    xs[i] = @intFromBool((try tape.take(data, 1))[0] != 0);
                },
                .int => {
                    if (tag != 0) return error.InvalidReplay;
                    const sub = (try tape.take(data, 1))[0];
                    xs[i] = try tape.readMagnitude(data, sub);
                    if (xs[i] < step.lo or xs[i] > step.hi) return error.InvalidReplay;
                },
            }
        }
        try tape.validateSuffix(data, n - p.counts[id], depth);
    }
    pub fn replay(p: *const Plan, s: Settings, blob: []const u8, out: *tape.Buffer) !Result {
        var raw: tape.Buffer = undefined;
        var scratch: tape.Buffer = undefined;
        var data = try tape.envelope(blob, &scratch, &raw);
        var xs: [capacity]i1096 = undefined;
        const draws = xs[0..p.draws];
        try p.consume(0, 0, &data, draws);
        const status: h.Status = switch (try s.invoke(.final, draws, false)) {
            .pass => .pass,
            .fail => .fail,
            else => return error.InvalidReplay,
        };
        return .{ .status = status, .blob = p.encode(draws, out) };
    }

    pub fn check(p: *const Plan, a: Allocator, s: Settings, out: *tape.Buffer) !Result {
        if (s.budget == 0) return error.InvalidBudget;
        var parent = Stream.root(s.seed);
        var valid: usize = 0;
        var bad: usize = 0;
        var storage: [capacity]i1096 = undefined;
        const xs = storage[0..p.draws];
        var seen = std.ArrayList([]const i1096).init(a);
        defer {
            for (seen.items) |row| a.free(row);
            seen.deinit();
        }
        var donor: []const i1096 = &.{};
        var remaining: usize = 0;
        while (valid < s.budget) {
            var copied = false;
            while (remaining > 0) {
                remaining -= 1;
                if (!p.copy(&parent, donor, xs)) continue;
                for (seen.items) |prev| {
                    if (std.mem.eql(i1096, xs, prev)) break;
                } else {
                    copied = true;
                    break;
                }
            }
            const root = if (valid + bad == 0 and s.budget > 1) null else parent.child();
            if (!copied) p.sample(root, xs);
            const verdict = try s.invoke(.generate, xs, false);
            if (verdict == .fail) {
                for (0..@as(usize, if (s.shrink) 5 else 4)) |_| if (try s.invoke(.unreported, xs, false) != .fail) return error.UnstableProperty;
                if (s.shrink) try @import("branch_shrink.zig").reduce(a, p, s, xs);
                const result = try p.replay(s, p.encode(xs, out), out);
                if (result.status != .fail) return error.UnstableProperty;
                return result;
            }
            if (p.group_count != 0) {
                try seen.ensureUnusedCapacity(1);
                seen.appendAssumeCapacity(try a.dupe(i1096, xs));
            }
            if (verdict == .pass) {
                valid += 1;
                if (valid >= 10 and !copied and p.group_count != 0) {
                    donor = seen.items[seen.items.len - 1];
                    remaining = 5;
                }
            } else {
                bad += 1;
                if (valid < 10 and bad >= 50 and !s.suppress_filter) return .{ .status = .health_check };
                if (bad > 458 + 100 * valid) break;
            }
            if (p.steps.len == 0) break;
        }
        return .{ .status = if (valid == 0) .unsatisfiable else .pass };
    }
};

const testing = std.testing;
const Counts = struct {
    calls: usize = 0,
    interrupted: usize = 0,
    accepted: usize = 0,
    last: [2]i1096 = .{ 0, 0 },
    threshold: i1096 = 17,
    fn record(ctx: ?*anyopaque, e: Event) !void {
        const c: *Counts = @ptrCast(@alignCast(ctx.?));
        c.calls += 1;
        c.interrupted += @intFromBool(e.verdict == .interrupted);
        c.accepted += @intFromBool(e.accepted);
        if (e.phase == .final) @memcpy(c.last[0..e.draws.len], e.draws);
    }
    fn checkSum(ctx: ?*anyopaque, xs: []const i1096) h.Verdict {
        const c: *Counts = @ptrCast(@alignCast(ctx.?));
        var sum: i1112 = 0;
        for (xs) |x| sum += x;
        return if (sum >= c.threshold) .fail else .pass;
    }
};

test "nested scalar failure reduces and replays under changed predicates" {
    const p = try Plan.init(&.{ .{ .op = .clone }, .{ .op = .clone, .source = 1 }, .{ .op = .int, .source = 2, .hi = 100 } });
    var buf: tape.Buffer = undefined;
    var replayed: tape.Buffer = undefined;
    for (0..8) |seed| {
        var c = Counts{};
        const opts = Settings{ .seed = seed, .budget = 80, .property = Counts.checkSum, .observe = Counts.record, .context = &c, .shrink = true };
        const r = try p.check(testing.allocator, opts, &buf);
        try testing.expectEqual(h.Status.fail, r.status);
        try testing.expectEqual(17, c.last[0]);
        try testing.expect(c.interrupted > 0);
        try testing.expectEqual(h.Status.fail, (try p.replay(opts, r.blob.?, &replayed)).status);
        c.threshold = 18;
        const fixed = try p.replay(opts, r.blob.?, &replayed);
        try testing.expectEqual(h.Status.pass, fixed.status);
        try testing.expectEqualStrings(r.blob.?, fixed.blob.?);
    }
}

test "paired draws, siblings visited in reverse, and transfers across unequal bounds" {
    const clone = Step{ .op = .clone };
    const first = Step{ .op = .int, .source = 1, .hi = 100 };
    const second = Step{ .op = .int, .source = 2, .hi = 100 };
    const Case = struct { steps: []const Step, calls: usize, cuts: usize, wins: usize, last: [2]i1096 };
    for ([_]Case{
        .{ .steps = &.{ clone, first, first }, .calls = 82, .cuts = 46, .wins = 4, .last = .{ 0, 17 } },
        .{ .steps = &.{ clone, clone, second, first }, .calls = 129, .cuts = 82, .wins = 9, .last = .{ 17, 0 } },
        .{ .steps = &.{ clone, .{ .op = .clone, .source = 1 }, second, .{ .op = .int, .source = 2, .hi = 9 } }, .calls = 167, .cuts = 108, .wins = 4, .last = .{ 8, 9 } },
    }) |case| {
        const p = try Plan.init(case.steps);
        var buf: tape.Buffer = undefined;
        var c = Counts{};
        const opts = Settings{ .seed = 42, .budget = 32, .property = Counts.checkSum, .observe = Counts.record, .context = &c, .shrink = true };
        const r = try p.check(testing.allocator, opts, &buf);
        try testing.expectEqual(h.Status.fail, r.status);
        try testing.expectEqual(case.calls, c.calls);
        try testing.expectEqual(case.cuts, c.interrupted);
        try testing.expectEqual(case.wins, c.accepted);
        try testing.expectEqual(case.last, c.last);
        c.threshold = 18;
        try testing.expectEqual(h.Status.pass, (try p.replay(opts, r.blob.?, &buf)).status);
    }
}

test "siblings have independent replay cursors and suffixes" {
    const clone = Step{ .op = .clone };
    const flag = Step{ .op = .boolean, .source = 1 };
    const x = Step{ .op = .int, .source = 2, .lo = -10, .hi = 10 };
    const y = Step{ .op = .int, .source = 1, .lo = 1, .hi = 30 };
    const p = try Plan.init(&.{ clone, clone, flag, x, y });
    const q = try Plan.init(&.{ clone, clone, x, flag, y });
    const prefix = try Plan.init(&.{ clone, clone, x });
    var c = Counts{ .threshold = -100 };
    var opts = Settings{ .budget = 1, .property = Counts.checkSum, .context = &c };
    var buf: tape.Buffer = undefined;
    var reencoded: tape.Buffer = undefined;
    var short: tape.Buffer = undefined;
    for (0..16) |seed| {
        opts.seed = seed;
        const blob = (try p.check(testing.allocator, opts, &buf)).blob.?;
        try testing.expectEqualStrings(blob, (try q.check(testing.allocator, opts, &reencoded)).blob.?);
        try testing.expectEqualStrings(blob, (try q.replay(opts, blob, &reencoded)).blob.?);
        try testing.expectEqualStrings((try prefix.check(testing.allocator, opts, &short)).blob.?, (try prefix.replay(opts, blob, &reencoded)).blob.?);
        const wrong = try Plan.init(&.{ clone, y });
        try testing.expectError(error.InvalidReplay, wrong.replay(opts, blob, &reencoded));
        const extra = try Plan.init(&.{ clone, clone, x, x });
        try testing.expectError(error.InvalidReplay, extra.replay(opts, blob, &reencoded));
    }
}

test "recursive records share limited match chains across wide integers" {
    const x = @as(i1096, 1) << 480;
    const p = try Plan.init(&.{ .{ .op = .clone }, .{ .op = .int, .source = 1, .lo = x, .hi = x }, .{ .op = .int, .source = 1, .lo = x + 1, .hi = x + 1 } });
    var buf: tape.Buffer = undefined;
    try testing.expectEqualStrings("AXicpcwxDQBACMDA9pNf8IR/W5DgAG7oWIH/OkRy4yxkzwI8IgCa", p.encode(&.{ x, x + 1 }, &buf));
}
