pub const arbitrary = @import("arbitrary.zig");
pub const branches = @import("branches.zig");
pub const floats = @import("floats.zig");
pub const sized = @import("sized.zig");
pub const wide = @import("wide.zig");
pub const composite = @import("composite.zig");
test {
    _ = branches;
    _ = composite;
    _ = sized;
    _ = floats;
    _ = wide;
    _ = arbitrary;
}
// Scalar property runner. All mutable state belongs to a single check.
const std = @import("std");
const Stream = @import("stream.zig");
pub const Kind = enum { boolean, weighted, integer, counted, dependent, affine, tuple, sample, constant, list, permutation, subsequence, dict, flatmap, filter };
pub const Verdict = enum { pass, reject, fail, interrupted };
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
    // Tuple fields, or one element program for a homogeneous list.
    // Without an explicit element, a list draws integers using bounds.
    parts: []const Program = &.{},
    population: usize = 0,
    minimum: usize = 0,
    maximum: usize = 0,
    bounds: Range = .{ .lo = 0, .hi = 1 },
    p: f64 = 0.5,
    scale: i128 = 1,
    offset: i128 = 0,
    divisor: i128 = 2,
    multiple_of: i128 = 1,
    sum_readings: bool = false,
    shrink_counted: bool = true,
    even_only: bool = false,
    suppress_filter: bool = false,
    sized: bool = false,
    fail_at: ?i128 = null,
    fail_through: ?i128 = null,

    pub fn positional(self: Program) bool {
        return self.kind == .permutation or self.kind == .subsequence or self.kind == .dict;
    }
    // A dictionary entry consumes a position and a Boolean under one marker.
    pub fn width(self: Program) usize {
        return if (self.kind == .dict) 2 else 1;
    }
    pub fn exhausted(self: Program, count: usize) bool {
        return self.positional() and count == self.population * self.width();
    }
    pub fn part(self: Program, i: usize) Program {
        return switch (self.kind) {
            .tuple => self.parts[i],
            .permutation, .subsequence, .dict => if (i % self.width() != 0) .{ .kind = .boolean } else .{ .kind = .integer, .bounds = .{ .lo = 0, .hi = @intCast(self.population - i / self.width() - 1) } },
            .counted => .{ .kind = .integer, .bounds = self.bounds },
            .flatmap => if (i == 0) .{ .kind = .integer, .bounds = self.bounds } else .{ .kind = .boolean },
            .list => if (self.parts.len == 0) .{ .kind = .integer, .bounds = self.bounds } else self.parts[0],
            else => self,
        };
    }
    pub fn length(self: Program) usize {
        return switch (self.kind) {
            .tuple => self.parts.len,
            .list, .subsequence => self.maximum,
            .permutation => self.population,
            .dict => self.maximum * 2,
            // Replay can declare a much larger domain than the event buffer.
            // Only the count on the tape determines how many slots are used.
            .counted => 1 + @as(usize, @intCast(@min(self.bounds.hi, tape.capacity - 1))),
            .flatmap => 1 + @as(usize, @intCast(self.bounds.hi)),
            .dependent, .filter => 3,
            else => 1,
        };
    }
    pub fn continuation(self: Program) ?Continuation {
        if ((self.kind != .list and self.kind != .subsequence and self.kind != .dict) or self.minimum == self.maximum) return null;
        const gap: f64 = @floatFromInt(self.maximum - self.minimum);
        const target: f64 = @floatFromInt(@max(self.minimum, 5));
        return .{ .minimum = self.minimum, .maximum = self.maximum, .p = 1.0 - 1.0 / (2.0 + @min(target, gap / 2.0)) };
    }
    pub fn elementBound(self: Program, count: i128) i128 {
        return if (self.sized) @divTrunc(self.bounds.hi, @max(count, 1)) else self.bounds.hi;
    }
    fn hasChoices(self: Program) bool {
        for (0..self.length()) |i| {
            if (self.part(i).kind != .constant) return true;
        }
        return false;
    }
    pub fn isBool(self: Program) bool {
        return self.kind == .boolean or self.kind == .weighted;
    }
    pub fn validate(self: Program) !void {
        try self.validateForReplay();
        if (self.sum_readings and self.fail_at == null) return error.Unsupported;
        if (self.sum_readings and self.shrink_counted and self.fail_at.? != 0 and
            (self.fail_at.? != 1 or self.bounds.hi < 1 or self.bounds.hi > 10 or self.multiple_of != 1 or self.even_only)) return error.Unsupported;
        if (self.sum_readings and !self.shrink_counted and (self.bounds.hi < 1 or self.bounds.hi > 10)) return error.Unsupported;
        if (self.sum_readings and (self.fail_at.? < 0 or (self.fail_through orelse self.fail_at.?) < self.fail_at.?)) return error.InvalidProgram;
        if (self.kind == .counted and self.bounds.hi >= capacity) return error.Unsupported;
        if (self.kind == .list) {
            const limit: usize = if (self.minimum == self.maximum) fixed_list_capacity else capacity;
            if (self.maximum > limit) return error.Unsupported;
        }
    }
    pub fn validateForReplay(self: Program) !void {
        if (self.sum_readings and self.kind != .counted) return error.InvalidProgram;
        if (self.positional() and self.population > capacity) return error.Unsupported;
        if (self.kind == .dict and self.maximum > capacity / 2) return error.Unsupported;
        if ((self.kind == .subsequence or self.kind == .dict) and (self.minimum > self.maximum or self.maximum > self.population)) return error.InvalidProgram;
        if (self.kind == .counted and self.bounds.lo != 0) return error.Unsupported;
        if (self.kind == .flatmap and (self.bounds.lo < 0 or self.bounds.hi >= capacity)) return error.Unsupported;
        if (self.kind == .list) {
            if (self.minimum > self.maximum) return error.InvalidProgram;
            if (self.maximum > replay_list_capacity or self.parts.len > 1 or
                self.even_only or self.multiple_of != 1) return error.Unsupported;
            const leaf = self.part(0);
            switch (leaf.kind) {
                .integer, .boolean, .weighted, .sample, .affine => try leaf.validateForReplay(),
                else => return error.Unsupported,
            }
        }
        if (self.kind == .tuple) {
            if (self.parts.len > capacity) return error.Unsupported;
            for (self.parts) |leaf| {
                if (leaf.positional() or leaf.kind == .counted or leaf.kind == .filter or leaf.kind == .flatmap or leaf.kind == .tuple or leaf.kind == .dependent or leaf.kind == .list) return error.Unsupported;
                try leaf.validateForReplay();
            }
        }
        if (self.kind == .filter and self.divisor <= 0) return error.InvalidProgram;
        if (self.bounds.lo > self.bounds.hi or self.multiple_of <= 0 or self.p < 0 or self.p > 1) return error.InvalidProgram;
        if (self.kind == .constant) return;
        for ([_]i128{ self.bounds.lo, self.bounds.hi }) |x| _ = try self.transform(x);
    }
    fn transform(self: Program, x: i128) !i128 {
        return std.math.cast(i128, @as(i256, x) * self.scale + self.offset) orelse error.Unsupported;
    }
    fn variableIntegers(self: Program) bool {
        return self.kind == .list and self.minimum < self.maximum and self.parts.len == 0 and self.bounds.lo == 0;
    }
    fn fixedPair(self: Program) bool {
        return self.kind == .list and self.minimum == 2 and self.maximum == 2 and
            self.parts.len == 0 and self.bounds.lo == 0;
    }
    fn verdict(self: Program, draws: []const i128) Verdict {
        var x: i256 = 0;
        if (self.sum_readings) {
            for (draws[1..]) |v| x += v;
        } else if (self.kind == .list) {
            for (draws) |v| x += v;
        } else if (draws.len > 0) x = draws[0];
        if (self.even_only and @rem(x, 2) != 0 or @rem(x, self.multiple_of) != 0) return .reject;
        if (self.fail_at) |a| if (x >= a and x <= (self.fail_through orelse x)) return .fail;
        return .pass;
    }
};
pub const capacity = 66; // one count followed by up to 65 draws
pub const Continuation = struct {
    minimum: usize,
    maximum: usize,
    p: f64,

    pub fn forced(self: Continuation, index: usize) bool {
        return index < self.minimum or index >= self.maximum;
    }
    fn more(self: Continuation, index: usize, rng: ?*Stream) bool {
        if (self.forced(index)) return index < self.minimum;
        return if (rng) |s| s.continueCollection(self.p) else false;
    }
};
// Replay reads directly into an event and never allocates a shrink mask.
pub const fixed_list_capacity = 96;
pub const replay_list_capacity = 128;
pub const Values = [tape.capacity]i128;
const zeros: Values = @splat(0);
pub fn scalar(x: i128) Values {
    var result = zeros;
    result[0] = x;
    return result;
}

// Generator and primitive spans are distinct even when they cover the
// same choices. Select repeated labels in order of first occurrence.
const Label = enum { attempt, mapped, integer, raw_int, boolean, raw_bool, sample, constant };
const Group = struct {
    label: Label,
    slots: [fixed_list_capacity]usize = undefined,
    len: usize = 0,
};
const Groups = struct {
    items: [std.meta.fields(Label).len]Group = undefined,
    len: usize = 0,
    fn add(self: *Groups, label: Label, i: usize) void {
        const group = for (self.items[0..self.len]) |*g| {
            if (g.label == label) break g;
        } else blk: {
            self.items[self.len] = .{ .label = label };
            self.len += 1;
            break :blk &self.items[self.len - 1];
        };
        group.slots[group.len] = i;
        group.len += 1;
    }
    fn collect(p: Program, count: usize) Groups {
        var result = Groups{};
        for (0..count) |i| {
            const leaf = p.part(i);
            if (leaf.kind == .constant) {
                // Adjacent empty spans share a choice position.
                if (i == 0 or p.part(i - 1).kind != .constant) result.add(.constant, i);
            } else if (leaf.isBool()) {
                result.add(.boolean, i);
                result.add(.raw_bool, i);
            } else {
                if (leaf.kind == .filter) result.add(.attempt, i);
                if (leaf.kind == .affine) result.add(.mapped, i);
                if (!p.positional()) result.add(if (leaf.kind == .sample) .sample else .integer, i);
                result.add(.raw_int, i);
            }
        }
        var n: usize = 0;
        for (result.items[0..result.len]) |g| {
            if (g.len < 2) continue;
            result.items[n] = g;
            n += 1;
        }
        result.len = n;
        return result;
    }
};
pub const Event = struct {
    phase: Phase,
    verdict: Verdict,
    values: Values,
    draws: Values,
    bounds: [tape.capacity]Range,
    count: usize,
    accepted: bool = false,
    partial: enum { complete, marker, element } = .complete,
    // Variable lists interleave a true marker before every element and
    // one final false marker. Indexing starts at zero, including the stop.
    continuation: ?Continuation = null,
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

// Two lists with identical zero-padded values can have different continuation
// tapes. Include the element count both in the mutation key and in replay.
pub const Prefix = struct { values: Values, count: usize };

pub const Runner = struct {
    p: Program,
    settings: Settings,
    fn invoke(self: Runner, phase: Phase, child: ?*Stream, prefix: ?Prefix, eligible: bool) !Event {
        const p = self.p;
        var e = Event{ .phase = phase, .verdict = .pass, .values = zeros, .draws = zeros, .bounds = @splat(p.bounds), .count = p.length() };
        e.continuation = p.continuation();
        if (prefix) |t| {
            if (p.kind != .filter and p.kind != .counted) e.count = t.count;
        }
        var remaining: [capacity]i128 = undefined;
        if (p.positional()) for (0..p.population) |i| {
            remaining[i] = @intCast(i);
        };
        for (0..e.count) |i| {
            if (i >= e.count) break;
            if (e.continuation) |c| {
                if (prefix == null and i % p.width() == 0 and !c.more(i / p.width(), child)) {
                    e.count = i;
                    break;
                }
            }
            const leaf = p.part(i);
            if (leaf.kind == .constant) {
                e.draws[i] = leaf.offset;
                continue;
            }
            e.bounds[i] = leaf.bounds;
            if (p.kind == .dependent and i == 2) e.bounds[i] = .{ .lo = @min(e.values[0], e.values[1]), .hi = @max(e.values[0], e.values[1]) };
            if (p.kind == .counted and i > 0) {
                if (phase != .generate and i >= prefix.?.count) {
                    if (phase != .shrink) return error.InvalidReplay;
                    e.count = i;
                    break;
                }
                e.bounds[i].hi = p.elementBound(e.values[0]);
            }
            const b = e.bounds[i];
            var x = if (prefix != null and i < prefix.?.count) prefix.?.values[i] else if (leaf.isBool()) @as(i128, @intFromBool(if (child) |s| s.boolean(leaf.p) else leaf.p == 1)) else if (child) |s| s.integer(b.lo, b.hi) else b.center();
            if (!b.valid(x)) {
                const repairable = (p.kind == .dependent and i == 2) or (p.kind == .counted and i > 0);
                if (phase != .generate or !repairable) return error.InvalidReplay;
                x = if (p.kind == .counted) @min(1, b.hi) else b.center();
            }
            e.values[i] = x;
            if (p.positional() and !leaf.isBool()) {
                const j: usize = @intCast(x);
                e.draws[i] = remaining[j];
                std.mem.copyForwards(i128, remaining[j..], remaining[j + 1 .. p.population - i / p.width()]);
            } else e.draws[i] = try leaf.transform(x);
            if (p.kind == .filter and @rem(x, p.divisor) != 0) e.count = i + 1;
            if ((p.kind == .flatmap or p.kind == .counted) and i == 0) e.count = 1 + @as(usize, @intCast(x));
        }
        if (p.kind == .subsequence) std.mem.sort(i128, e.draws[0..e.count], {}, std.sort.asc(i128));
        const draws = e.draws[if (p.kind == .filter) e.count - 1 else 0..e.count];
        const exhausted_filter = p.kind == .filter and @rem(draws[0], p.divisor) == 0;
        e.verdict = if ((p.kind == .counted and e.count != e.values[0] + 1) or exhausted_filter or (phase == .shrink and p.fixedPair() and e.count < 2)) .interrupted else if (self.settings.property) |f| f(draws) else p.verdict(draws);
        e.accepted = eligible and e.verdict == .fail;
        if (self.settings.observe) |observe| try observe(self.settings.context, e);
        return e;
    }
    pub fn countProbe(self: Runner, xs: Prefix, eligible: bool) !bool {
        return (try self.invoke(.shrink, null, xs, eligible)).verdict == .fail;
    }
    pub fn listProbe(self: Runner, xs: Prefix, eligible: bool) !bool {
        return (try self.invoke(.shrink, null, xs, eligible)).verdict == .fail;
    }
    pub fn interrupt(self: Runner, xs: Prefix, waiting_for_element: bool) !void {
        if (self.settings.observe) |observe| try observe(self.settings.context, .{
            .phase = .shrink,
            .verdict = .interrupted,
            .values = xs.values,
            .count = xs.count,
            .draws = zeros,
            .bounds = @splat(self.p.bounds),
            .continuation = self.p.continuation(),
            .partial = if (waiting_for_element) .element else .marker,
        });
    }
    pub fn pairProbe(self: Runner, xs: []const i256, eligible: bool) anyerror!bool {
        var prefix = Prefix{ .values = zeros, .count = xs.len };
        for (xs, 0..) |x, i| prefix.values[i] = @intCast(x);
        return (try self.invoke(.shrink, null, prefix, eligible)).verdict == .fail;
    }
    pub fn probe(self: Runner, x: i128, eligible: bool) anyerror!bool {
        return (try self.invoke(.shrink, null, .{ .values = scalar(x), .count = 1 }, eligible)).verdict == .fail;
    }
};

pub fn replay(p: Program, settings: Settings, values: Values) !Event {
    try p.validate();
    const r = Runner{ .p = p, .settings = settings };
    if (p.continuation() != null) return error.Unsupported;
    const e = try r.invoke(.final, null, .{ .values = values, .count = p.length() }, false);
    if (e.verdict != .fail) return error.DidNotReproduce;
    return e;
}

pub fn check(allocator: std.mem.Allocator, p: Program, settings: Settings) !Result {
    try p.validate();
    if (p.kind == .list and p.fail_at != null and !p.fixedPair() and !p.variableIntegers()) return error.Unsupported;
    if (settings.budget == 0) return error.InvalidBudget;
    if (p.sum_readings and ((!p.shrink_counted and settings.budget > 24) or (settings.budget == 1 and p.bounds.hi > 10))) return error.Unsupported;
    const r = Runner{ .p = p, .settings = settings };
    var root = Stream.root(settings.seed);
    var valid: usize = 0;
    var invalid: usize = 0;
    var seen = std.AutoHashMap(Prefix, void).init(allocator);
    defer seen.deinit();
    var groups = Groups{};
    var source: Event = undefined;
    var remaining: usize = 0;
    while (valid < settings.budget) {
        var prefix: ?Prefix = null;
        while (remaining > 0) {
            remaining -= 1;
            const group = groups.items[root.index(groups.len)];
            const first = root.index(group.len);
            const k = root.index(group.len - 1);
            const i = group.slots[first];
            const j = group.slots[k + @as(usize, @intFromBool(k >= first))];
            if (group.label == .constant or p.part(i).p != p.part(j).p) continue;
            if (!std.meta.eql(source.bounds[i], source.bounds[j])) continue;
            var t = source.values;
            const x = t[if (root.word() >> 63 != 0) @min(i, j) else @max(i, j)];
            t[i] = x;
            t[j] = x;
            const candidate = Prefix{ .count = source.count, .values = t };
            if (!seen.contains(candidate)) {
                prefix = candidate;
                break;
            }
        }
        var child = if (valid + invalid == 0 and settings.budget > 1) null else @as(?Stream, root.child());
        const e = try r.invoke(.generate, if (child) |*s| s else null, prefix, false);
        switch (e.verdict) {
            .pass => {
                // A singleton range still emits a choice. Only a genuinely
                // empty choice tape ends successful generation early.
                if (!p.hasChoices()) break;
                valid += 1;
            },
            .reject, .interrupted => {
                invalid += 1;
                if (valid < 10 and invalid >= 50 and !p.suppress_filter) return .{ .status = .health_check };
                if (invalid > 458 + 100 * valid) return .{ .status = if (valid == 0) .unsatisfiable else .pass };
            },

            .fail => {
                if (p.kind != .counted and p.kind != .integer and p.kind != .affine and !p.fixedPair() and !p.variableIntegers()) return error.Unsupported;
                if (p.sum_readings and p.shrink_counted and p.fail_at == 1 and (e.count < 2 or e.values[1] == 0)) return error.Unsupported;
                const original = Prefix{ .values = e.values, .count = e.count };
                const reduce = p.kind != .counted or p.shrink_counted;
                const checks: usize = if (reduce) 5 else 4;
                for (0..checks) |_| if ((try r.invoke(.unreported, null, original, false)).verdict != .fail) return error.UnstableFailure;
                if (p.kind == .counted) {
                    const xs = if (reduce) try @import("counted.zig").minimize(allocator, r, &root, e) else original;
                    const final = try r.invoke(.final, null, xs, false);
                    if (final.verdict != .fail) return error.DidNotReproduce;
                    return .{ .status = .fail, .final = final };
                }
                if (p.variableIntegers()) {
                    const xs = try @import("list_shrink.zig").minimize(allocator, r, &root, .{ .values = e.values, .count = e.count });
                    const final = try r.invoke(.final, null, xs, false);
                    if (final.verdict != .fail) return error.DidNotReproduce;
                    return .{ .status = .fail, .final = final };
                }
                if (p.fixedPair()) {
                    const pair = try @import("shrink.zig").minimizePair(allocator, r, p.bounds.hi, e.values[0..2].*);
                    var values = zeros;
                    values[0..2].* = pair;
                    return .{ .status = .fail, .final = try replay(p, settings, values) };
                }
                const best = try @import("shrink.zig").minimize(allocator, r, p.bounds.lo, p.bounds.hi, e.values[0]);
                return .{ .status = .fail, .final = try replay(p, settings, scalar(best)) };
            },
        }
        if (e.verdict != .reject or p.kind == .counted) {
            if (e.count >= 2) {
                try seen.put(.{ .values = e.values, .count = e.count }, {});
                if (e.verdict == .pass and valid >= 10 and prefix == null) {
                    groups = Groups.collect(p, e.count);
                    if (groups.len != 0) {
                        source = e;
                        remaining = 5;
                    }
                }
            }
        }
    }
    return .{ .status = .pass };
}

pub const tape = @import("tape.zig");
// Decode only the choices used by this property. A shorter replay body
// can consume a prefix of a longer tape, including the empty prefix.
pub fn replayEvent(p: Program, settings: Settings, blob: []const u8) !Event {
    try p.validateForReplay();
    if (p.kind == .integer or p.kind == .affine) {
        const x = std.math.cast(i128, try tape.decodeWide(blob)) orelse return error.InvalidReplay;
        const runner = Runner{ .p = p, .settings = settings };
        return runner.invoke(.final, null, .{ .values = scalar(x), .count = 1 }, false);
    }
    const records = try tape.read(blob);
    var prefix = Prefix{ .values = zeros, .count = 0 };
    var pos: usize = 0;
    while (true) {
        const i = prefix.count;
        if (p.exhausted(i)) break;
        if (p.kind == .filter and i > 0 and @rem(prefix.values[i - 1], p.divisor) != 0) break;
        if ((p.kind == .flatmap or p.kind == .counted) and i > 0 and i > prefix.values[0]) break;
        if (if (i % p.width() == 0) p.continuation() else null) |c| {
            const index = i / p.width();
            if (c.forced(index)) {
                if (index >= c.minimum) break;
            } else {
                const marker = try records.at(pos);
                if (marker != .boolean) return error.InvalidReplay;
                if (!marker.boolean) break;
            }
            pos += 1;
        } else if (i == p.length()) break;
        const leaf = p.part(i);
        if (leaf.kind != .constant) {
            const item = try records.at(pos);
            pos += 1;
            if (leaf.isBool()) {
                if (item != .boolean or (leaf.p == 0 and item.boolean) or (leaf.p == 1 and !item.boolean)) return error.InvalidReplay;
                prefix.values[i] = @intFromBool(item.boolean);
            } else {
                if (item != .integer) return error.InvalidReplay;
                if ((p.kind == .flatmap or p.kind == .counted) and i == 0 and !p.bounds.valid(item.integer)) return error.InvalidReplay;
                if (p.kind == .counted and i == 0 and item.integer >= tape.capacity) return error.Unsupported;
                prefix.values[i] = item.integer;
            }
        }
        prefix.count += 1;
    }
    const runner = Runner{ .p = p, .settings = settings };
    return runner.invoke(.final, null, prefix, false);
}

pub fn replayBlob(p: Program, settings: Settings, blob: []const u8) !Event {
    const event = try replayEvent(p, settings, blob);
    if (event.verdict != .fail) return error.DidNotReproduce;
    return event;
}

pub fn encodeEvent(p: Program, e: Event, buf: *tape.Buffer) []const u8 {
    var records = tape.Records{};
    for (0..e.count) |i| {
        if (e.continuation != null and i % p.width() == 0) records.append(.{ .boolean = true });
        const leaf = p.part(i);
        if (leaf.kind == .constant) continue;
        records.append(if (leaf.isBool()) .{ .boolean = e.values[i] != 0 } else .{ .integer = e.values[i] });
    }
    if (e.partial != .marker and e.continuation != null and !p.exhausted(e.count)) records.append(.{ .boolean = e.partial == .element });
    return records.encode(buf);
}

const testing = std.testing;
test "dependent copies stay in the new interval, stale replays do not" {
    const Observer = struct {
        count: usize = 0,
        last: Values = zeros,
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
    try testing.expectEqual([_]i128{ 1, 1, 1 } ++ zeros[3..].*, state.last);
    try testing.expectError(error.InvalidReplay, replay(p, opts, [_]i128{ 0, 0, 1 } ++ zeros[3..].*));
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

test "an empty tape stops generation but a singleton draw does not" {
    const Observer = struct {
        fn count(ctx: ?*anyopaque, _: Event) !void {
            const calls: *usize = @ptrCast(@alignCast(ctx.?));
            calls.* += 1;
        }
    };
    var calls: usize = 0;
    const options = Settings{ .seed = 3326683750980294958, .budget = 2, .context = &calls, .observe = Observer.count };
    const constant = Program{ .kind = .constant };
    const singleton = Program{ .kind = .sample, .bounds = .{ .lo = 0, .hi = 0 } };
    _ = try check(testing.allocator, .{ .kind = .tuple, .parts = &.{ constant, constant } }, options);
    try testing.expectEqual(1, calls);
    calls = 0;
    _ = try check(testing.allocator, .{ .kind = .tuple, .parts = &.{ constant, singleton } }, options);
    try testing.expectEqual(2, calls);
}

test "mixed tuples keep constants out of the span offsets and transform raw choices" {
    const parts = [_]Program{
        .{ .kind = .constant, .offset = 17 },          .{ .kind = .constant, .offset = -1 },
        .{ .kind = .affine, .scale = 3, .offset = 5 }, .{ .kind = .sample },
        .{ .kind = .weighted, .p = 1 },
    };
    const p = Program{ .kind = .tuple, .parts = &parts };
    const groups = Groups.collect(p, p.length());
    try testing.expectEqual(1, groups.len);
    try testing.expectEqualSlices(usize, &.{ 2, 3 }, groups.items[0].slots[0..2]);
    const runner = Runner{ .p = p, .settings = .{ .seed = 1 } };
    const event = try runner.invoke(.generate, null, null, false);
    try testing.expectEqualSlices(i128, &.{ 17, -1, 5, 0, 1 }, event.draws[0..event.count]);
}

test "collection continuations stop at the limit and preserve multiplicity" {
    const Sizes = struct {
        sizes: [16]usize = undefined,
        count: usize = 0,
        fn record(ctx: ?*anyopaque, e: Event) !void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            const c = e.continuation.?;
            try testing.expectEqual(@as(f64, 1.0 - 1.0 / 3.5), c.p);
            try testing.expect(e.count >= c.minimum and e.count <= c.maximum);
            for (0..e.count) |i| {
                try testing.expectEqual(i < 2, c.forced(i));
                try testing.expectEqual(@as(i128, 0), e.draws[i]);
            }
            try testing.expectEqual(e.count == 5, c.forced(e.count));
            self.sizes[self.count] = e.count;
            self.count += 1;
        }
    };
    var observations = Sizes{};
    _ = try check(testing.allocator, .{ .kind = .list, .bounds = .{ .lo = 0, .hi = 0 }, .minimum = 2, .maximum = 5 }, .{ .seed = 11, .budget = 16, .context = &observations, .observe = Sizes.record });
    try testing.expectEqual(16, observations.count);
    try testing.expectEqualSlices(usize, &.{ 2, 5, 5, 4, 5, 3, 4, 2, 2, 5, 5, 3, 5, 4, 4, 3 }, &observations.sizes);
}

test "empty lists without continuation choices stop early, variable boolean lists mutate" {
    const Capture = struct {
        count: usize = 0,
        fn record(ctx: ?*anyopaque, e: Event) !void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.count += 1;
            if (self.count == 1) try testing.expectEqual(0, e.count);
            if (self.count == 11) try testing.expectEqualSlices(i128, &.{ 1, 0, 0, 0, 1 }, e.draws[0..e.count]);
        }
    };
    var capture = Capture{};
    const settings = Settings{ .seed = 11, .budget = 16, .context = &capture, .observe = Capture.record };
    _ = try check(testing.allocator, .{ .kind = .list }, settings);
    try testing.expectEqual(1, capture.count);
    capture.count = 0;
    _ = try check(testing.allocator, .{ .kind = .list, .maximum = 5, .parts = &.{.{ .kind = .boolean }} }, settings);
    try testing.expectEqual(16, capture.count);
}

test "fixed vectors preserve integer precision and unsupported sums fail explicitly" {
    const Property = struct {
        fn bounded(xs: []const i128) Verdict {
            if (xs.len != 33) return .fail;
            for (xs) |x| if (x < 9007199254740992 or x > 9007199254740993) return .fail;
            return .pass;
        }
    };
    var p = Program{ .kind = .list, .minimum = 33, .maximum = 33, .bounds = .{ .lo = 9007199254740992, .hi = 9007199254740993 } };
    try testing.expect(p.continuation() == null);
    const settings = Settings{ .seed = 103, .budget = 64, .property = Property.bounded };
    try testing.expectEqual(Status.pass, (try check(testing.allocator, p, settings)).status);
    p.fail_at = 2;
    try testing.expectError(error.Unsupported, check(testing.allocator, p, settings));
    p.fail_at = null;
    p.maximum = capacity + 1;
    try testing.expectError(error.Unsupported, check(testing.allocator, p, settings));
}

test "variable list replay reconstructs forced markers and reports changed predicates" {
    var p = Program{ .kind = .list, .minimum = 1, .maximum = 2, .bounds = .{ .lo = 0, .hi = 9 }, .fail_at = 7 };
    const opts = Settings{ .seed = 0 };
    var records = tape.Records{};
    records.append(.{ .boolean = true });
    records.append(.{ .integer = 3 });
    records.append(.{ .boolean = true });
    records.append(.{ .integer = 4 });
    var buf: tape.Buffer = undefined;
    const omitted = try replayBlob(p, opts, records.encode(&buf));
    records.append(.{ .boolean = false });
    const blob = records.encode(&buf);
    var output: tape.Buffer = undefined;
    try testing.expectEqualStrings(blob, encodeEvent(p, omitted, &output));
    const event = try replayBlob(p, opts, blob);
    try testing.expectEqualSlices(i128, &.{ 3, 4 }, event.draws[0..event.count]);
    p.fail_at = 8;
    try testing.expectEqual(Verdict.pass, (try replayEvent(p, opts, blob)).verdict);
    try testing.expectError(error.DidNotReproduce, replayBlob(p, opts, blob));
    p.fail_at = 7;
    records.items[4] = .{ .boolean = true };
    records.items[0] = .{ .integer = 0 };
    const replaced = try replayBlob(p, opts, records.encode(&buf));
    try testing.expectEqualSlices(i128, &.{ 3, 4 }, replaced.draws[0..replaced.count]);
    records.items[2] = .{ .integer = 1 };
    try testing.expectError(error.InvalidReplay, replayEvent(p, opts, records.encode(&buf)));
}

test "tuple replay preserves the consumed prefix and rejects type changes" {
    var records = tape.Records{};
    records.append(.{ .integer = std.math.minInt(i128) });
    records.append(.{ .boolean = false });
    var buf: tape.Buffer = undefined;
    const blob = records.encode(&buf);
    const leaf = Program{ .kind = .integer, .bounds = .{ .lo = std.math.minInt(i128), .hi = 0 } };
    const p = Program{ .kind = .tuple, .parts = &.{leaf} };
    const event = try replayEvent(p, .{ .seed = 0 }, blob);
    var prefix: tape.Buffer = undefined;
    try testing.expectEqual(std.math.minInt(i128), try tape.decode(encodeEvent(p, event, &prefix)));
    try testing.expectError(error.InvalidReplay, replayEvent(.{ .kind = .boolean }, .{ .seed = 0 }, blob));
    try testing.expectError(error.InvalidReplay, replayEvent(.{ .kind = .tuple, .parts = &.{ leaf, .{ .kind = .weighted, .p = 1 } } }, .{ .seed = 0 }, blob));
}

test "pair reduction counts improvements separately from callbacks" {
    const Audit = struct {
        accepted: usize = 0,
        attempts: usize = 0,
        fn record(ctx: ?*anyopaque, event: Event) !void {
            const audit: *@This() = @ptrCast(@alignCast(ctx.?));
            if (event.phase != .shrink) return;
            try testing.expect(audit.accepted < 500);
            audit.attempts += 1;
            if (event.accepted) audit.accepted += 1;
        }
    };
    const hi = @as(i128, 1) << 60;
    const p = Program{ .kind = .list, .bounds = .{ .lo = 0, .hi = hi }, .minimum = 2, .maximum = 2, .fail_at = hi + 1 };
    var audit = Audit{};
    const result = try check(testing.allocator, p, .{ .seed = 17511437125488159440, .budget = 31, .observe = Audit.record, .context = &audit });
    try testing.expectEqual(500, audit.accepted);
    try testing.expectEqual(1092, audit.attempts);
    try testing.expectEqualSlices(i128, &.{ 33554432, 1152921504573292545 }, result.final.?.draws[0..2]);
}

test "self-hosted pair thresholds, failure blobs and changed predicates" {
    for (0..16) |seed| {
        const p = Program{ .kind = .list, .minimum = 2, .maximum = 2, .bounds = .{ .lo = 0, .hi = 9 }, .fail_at = 12 };
        const opts = Settings{ .seed = seed, .budget = 128 };
        const failure = (try check(testing.allocator, p, opts)).final.?;
        try testing.expectEqualSlices(i128, &.{ 3, 9 }, failure.draws[0..2]);
        var buf: tape.Buffer = undefined;
        const blob = encodeEvent(p, failure, &buf);
        const replayed = try replayBlob(p, opts, blob);
        try testing.expectEqual(failure.draws, replayed.draws);
        var changed = p;
        changed.fail_at = 13;
        try testing.expectError(error.DidNotReproduce, replayBlob(changed, opts, blob));
    }
}

test "positions are drawn without replacement and subsequences preserve source order" {
    const Property = struct {
        fn distinct(xs: []const i128) Verdict {
            var seen = [_]bool{false} ** 17;
            for (xs) |v| {
                const i = std.math.cast(usize, v) orelse return .fail;
                if (i >= seen.len or seen[i]) return .fail;
                seen[i] = true;
            }
            return .pass;
        }
        fn ordered(xs: []const i128) Verdict {
            if (distinct(xs) != .pass or !std.sort.isSorted(i128, xs, {}, std.sort.asc(i128))) return .fail;
            return .pass;
        }
    };
    for ([_]usize{ 0, 1, 2, 7, 17 }) |n| {
        var p = Program{ .kind = .permutation, .population = n };
        const settings = Settings{ .seed = 123, .budget = 120, .property = Property.distinct };
        try testing.expectEqual(Status.pass, (try check(testing.allocator, p, settings)).status);
        p.kind = .subsequence;
        p.maximum = n;
        try testing.expectEqual(Status.pass, (try check(testing.allocator, p, .{ .seed = 987, .budget = 120, .property = Property.ordered })).status);
    }
}

test "dictionary replay stops at exhaustion and checks shrinking position bounds" {
    var p = Program{ .kind = .dict, .population = 2, .minimum = 1, .maximum = 2 };
    const opts = Settings{ .seed = 3 };
    var records = tape.Records{};
    for ([_]i128{ 1, 0 }) |v| {
        records.append(.{ .boolean = true });
        records.append(.{ .integer = v });
        records.append(.{ .boolean = v == 0 });
    }
    var buf: tape.Buffer = undefined;
    var output: tape.Buffer = undefined;
    const blob = records.encode(&buf);
    const event = try replayEvent(p, opts, blob);
    try testing.expectEqualSlices(i128, &.{ 1, 0, 0, 1 }, event.draws[0..event.count]);
    try testing.expectEqualStrings(blob, encodeEvent(p, event, &output));
    records.items[4] = .{ .integer = 1 };
    try testing.expectError(error.InvalidReplay, replayEvent(p, opts, records.encode(&buf)));
    p.population = 3;
    // With positions left, reaching maximum size supplies the forced stop.
    const full = try replayEvent(p, opts, records.encode(&buf));
    records.append(.{ .boolean = false });
    try testing.expectEqualStrings(records.encode(&buf), encodeEvent(p, full, &output));
    p.population = capacity / 2 + 1;
    p.maximum = capacity / 2 + 1;
    try testing.expectError(error.Unsupported, p.validate());
}

test "dependent Boolean list consumes only the selected prefix" {
    const p = Program{ .kind = .flatmap, .bounds = .{ .lo = 0, .hi = 63 } };
    const opts = Settings{ .seed = 3 };
    var records = tape.Records{};
    records.append(.{ .integer = 2 });
    records.append(.{ .boolean = true });
    var buf: tape.Buffer = undefined;
    try testing.expectError(error.InvalidReplay, replayEvent(p, opts, records.encode(&buf)));
    records.append(.{ .boolean = false });
    const event = try replayEvent(p, opts, records.encode(&buf));
    try testing.expectEqualSlices(i128, &.{ 2, 1, 0 }, event.draws[0..event.count]);
    records.items[0] = .{ .integer = 0 };
    const empty = try replayEvent(p, opts, records.encode(&buf));
    try testing.expectEqual(@as(usize, 1), empty.count);
    try testing.expectEqual(@as(usize, 1), (try tape.read(encodeEvent(p, empty, &buf))).len);
    records.items[0] = .{ .integer = 64 };
    try testing.expectError(error.InvalidReplay, replayEvent(p, opts, records.encode(&buf)));
}

test "filter retries are observable but only a surviving integer reaches the property" {
    const Property = struct {
        fn odd(xs: []const i128) Verdict {
            return if (xs.len == 1 and @rem(xs[0], 2) != 0) .pass else .fail;
        }
        fn record(ctx: ?*anyopaque, e: Event) !void {
            const index: *usize = @ptrCast(@alignCast(ctx.?));
            defer index.* += 1;
            try testing.expect(e.count >= 1 and e.count <= 3);
            for (e.values[0 .. e.count - 1]) |x| try testing.expect(@rem(x, 2) == 0);
            if (e.verdict == .interrupted) try testing.expectEqual(@as(usize, 3), e.count);
            // F155. An exhausted draw cannot seed the next mutation.
            if (index.* == 43) try testing.expectEqualSlices(i128, &.{ 0, 4, -4 }, e.values[0..e.count]);
            if (index.* == 44) try testing.expectEqualSlices(i128, &.{3}, e.values[0..e.count]);
        }
    };
    var index: usize = 0;
    var p = Program{ .kind = .filter, .bounds = .{ .lo = -5, .hi = 5 }, .divisor = 2 };
    const opts = Settings{ .seed = 8316709377438139648, .budget = 64, .property = Property.odd, .context = &index, .observe = Property.record };
    try testing.expectEqual(Status.pass, (try check(testing.allocator, p, opts)).status);
    try testing.expect(index >= 64);
    p.bounds = .{ .lo = 0, .hi = 0 };
    try testing.expectEqual(Status.health_check, (try check(testing.allocator, p, .{ .seed = 1 })).status);
    p.suppress_filter = true;
    try testing.expectEqual(Status.unsatisfiable, (try check(testing.allocator, p, .{ .seed = 1 })).status);
}

test "filter replay rejects a missing retry and ignores choices after a success" {
    const p = Program{ .kind = .filter, .bounds = .{ .lo = 0, .hi = 5 }, .divisor = 2 };
    var records = tape.Records{};
    var buf: tape.Buffer = undefined;
    records.append(.{ .integer = 0 });
    try testing.expectError(error.InvalidReplay, replayEvent(p, .{ .seed = 0 }, records.encode(&buf)));
    records.append(.{ .integer = 3 });
    records.append(.{ .integer = 2 });
    const e = try replayEvent(p, .{ .seed = 0 }, records.encode(&buf));
    try testing.expectEqual(@as(usize, 2), e.count);
    try testing.expectEqual(Verdict.pass, e.verdict);
    records.items[1] = .{ .integer = 4 };
    try testing.expectEqual(Verdict.interrupted, (try replayEvent(p, .{ .seed = 0 }, records.encode(&buf))).verdict);
}

test "deleting to the minimum still tries the next incomplete span" {
    const Log = struct {
        n: usize = 0,
        fn record(ctx: ?*anyopaque, e: Event) !void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            defer self.n += 1;
            if (self.n == 18 or self.n == 19) {
                try testing.expect(e.verdict == .interrupted and e.partial == .element and !e.accepted);
                try testing.expectEqualSlices(i128, &.{1}, e.values[0..e.count]);
            }
            if (self.n == 20) try testing.expect(e.verdict == .pass);
            if (self.n == 23) try testing.expect(e.verdict == .interrupted and e.partial == .marker);
        }
    };
    var log = Log{};
    const p = Program{ .kind = .list, .minimum = 2, .maximum = 10, .bounds = .{ .lo = 0, .hi = 1 }, .fail_at = 1 };
    const settings = Settings{ .seed = 12128749746589158075, .budget = 1, .context = &log, .observe = Log.record };
    const e = (try check(testing.allocator, p, settings)).final.?;
    try testing.expect(log.n > 23);
    try testing.expectEqualSlices(i128, &.{ 0, 1 }, e.draws[0..e.count]);
}
test "variable lists shrink through a native property and replay with a new threshold" {
    const Sum = struct {
        fn property(xs: []const i128) Verdict {
            var sum: i128 = 0;
            for (xs) |x| sum += x;
            return if (sum >= 13) .fail else .pass;
        }
    };
    for (0..12) |seed| {
        var p = Program{ .kind = .list, .minimum = seed % 3, .maximum = 5, .bounds = .{ .lo = 0, .hi = 6 } };
        const opts = Settings{ .seed = seed, .budget = 128, .property = Sum.property };
        const e = (try check(testing.allocator, p, opts)).final.?;
        try testing.expectEqualSlices(i128, &.{ 1, 6, 6 }, e.draws[0..e.count]);
        var buf: tape.Buffer = undefined;
        const blob = encodeEvent(p, e, &buf);
        const played = try replayBlob(p, opts, blob);
        try testing.expectEqualSlices(i128, e.values[0..e.count], played.values[0..played.count]);
        p.fail_at = 14;
        try testing.expectEqual(Verdict.pass, (try replayEvent(p, .{ .seed = seed }, blob)).verdict);
    }
}

test "different repeated windows produce the same incomplete prefix" {
    const Log = struct {
        calls: usize = 0,
        fn record(ctx: ?*anyopaque, e: Event) !void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            defer self.calls += 1;
            if (self.calls >= 36 and self.calls <= 38) {
                try testing.expect(e.verdict == .interrupted and e.partial == .element and !e.accepted);
                try testing.expectEqualSlices(i128, &.{ 0, 2 }, e.values[0..e.count]);
            }
        }
    };
    for ([_]i128{ 1, 2 }) |threshold| {
        var log = Log{};
        const p = Program{ .kind = .list, .minimum = 3, .maximum = 4, .bounds = .{ .lo = 0, .hi = 2 }, .fail_at = threshold };
        const opts = Settings{ .seed = 1451875, .budget = 1, .context = &log, .observe = Log.record };
        const e = (try check(testing.allocator, p, opts)).final.?;
        try testing.expect(log.calls > 38);
        try testing.expectEqualSlices(i128, &.{ 0, 0, threshold }, e.draws[0..e.count]);
    }
}

test "minimum five dynamic failure block matches and replays" {
    var p = Program{ .kind = .list, .minimum = 5, .maximum = 8, .bounds = .{ .lo = 0, .hi = 1 }, .fail_at = 1 };
    const opts = Settings{ .seed = 1453921, .budget = 11 };
    const failure = (try check(testing.allocator, p, opts)).final.?;
    var buf: tape.Buffer = undefined;
    const blob = encodeEvent(p, failure, &buf);
    try testing.expectEqualStrings("AXicjcYxAQAADMKw9t38+wUJXMkDysmWGgkXAE8=", blob);
    const played = try replayBlob(p, opts, blob);
    try testing.expectEqualSlices(i128, &.{ 0, 0, 0, 0, 1 }, played.draws[0..played.count]);
    p.fail_at = 2;
    try testing.expectError(error.DidNotReproduce, replayBlob(p, opts, blob));
}

test "sized count properties minimize the length, replay, and respond to a changed predicate" {
    const Callback = struct {
        fn property(xs: []const i128) Verdict {
            std.debug.assert(xs.len == xs[0] + 1);
            for (xs[1..]) |v| std.debug.assert(v >= 0 and v * xs[0] <= 10);
            return if (xs[0] >= 3) .fail else .pass;
        }
    };
    var p = Program{ .kind = .counted, .bounds = .{ .lo = 0, .hi = 10 }, .sized = true };
    for (0..16) |seed| {
        const opts = Settings{ .seed = seed, .property = Callback.property };
        const e = (try check(testing.allocator, p, opts)).final.?;
        try testing.expectEqualSlices(i128, &.{ 3, 0, 0, 0 }, e.values[0..e.count]);
        var buf: tape.Buffer = undefined;
        const blob = encodeEvent(p, e, &buf);
        _ = try replayBlob(p, opts, blob);
        p.fail_at = 4;
        try testing.expectError(error.DidNotReproduce, replayBlob(p, .{ .seed = seed }, blob));
    }
}
test "long count probes stop after sixteen extra draws and require a complete replay" {
    const Watch = struct {
        partial: usize = 0,
        fn record(ctx: ?*anyopaque, e: Event) !void {
            const w: *@This() = @ptrCast(@alignCast(ctx.?));
            if (e.verdict == .interrupted and e.values[0] == 65) {
                try testing.expectEqual(17, e.count);
                try testing.expect(!e.accepted);
                w.partial += 1;
            }
        }
    };
    var watch = Watch{};
    var p = Program{ .kind = .counted, .bounds = .{ .lo = 0, .hi = 65 }, .fail_at = 0, .sized = true };
    const opts = Settings{ .seed = 2, .context = &watch, .observe = Watch.record };
    _ = try check(testing.allocator, p, opts);
    try testing.expectEqual(1, watch.partial);
    var buf: tape.Buffer = undefined;
    var records = tape.Records{};
    records.append(.{ .integer = 65 });
    try testing.expectError(error.InvalidReplay, replayEvent(p, opts, records.encode(&buf)));
    for (0..65) |_| records.append(.{ .integer = 1 });
    try testing.expectEqual(66, (try replayBlob(p, opts, records.encode(&buf))).count);
    records.items[65] = .{ .integer = 2 };
    try testing.expectError(error.InvalidReplay, replayEvent(p, opts, records.encode(&buf)));
    p.bounds.hi = 66;
    try testing.expectError(error.Unsupported, p.validate());
}

test "increasing a generated count repairs stale elements only during generation" {
    const r = Runner{ .p = .{ .kind = .counted, .bounds = .{ .lo = 0, .hi = 2 }, .sized = true }, .settings = .{ .seed = 1 } };
    var prefix = Prefix{ .values = zeros, .count = 3 };
    prefix.values[0] = 2;
    prefix.values[1] = 2;
    const e = try r.invoke(.generate, null, prefix, false);
    try testing.expectEqualSlices(i128, &.{ 2, 1, 0 }, e.values[0..e.count]);
    try testing.expectError(error.InvalidReplay, r.invoke(.final, null, prefix, false));
}

test "deletion preserves priority of productive integer passes" {
    const Log = struct {
        calls: usize = 0,
        fn record(ctx: ?*anyopaque, e: Event) !void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            defer self.calls += 1;
            if (self.calls == 130) try testing.expect(e.accepted);
            const probes = [_][3]i128{ .{ 3, 0, 3 }, .{ 3, 1, 3 }, .{ 3, 3, 0 }, .{ 3, 3, 1 }, .{ 3, 3, 2 }, .{ 1, 1, 1 } };
            if (self.calls >= 131 and self.calls < 131 + probes.len) {
                try testing.expectEqualSlices(i128, &probes[self.calls - 131], e.draws[0..e.count]);
            }
        }
    };
    var log = Log{};
    const p = Program{ .kind = .list, .minimum = 3, .maximum = 5, .bounds = .{ .lo = 0, .hi = 3 }, .fail_at = 9 };
    const opts = Settings{ .seed = 1451900, .budget = 3, .context = &log, .observe = Log.record };
    const e = (try check(testing.allocator, p, opts)).final.?;
    try testing.expectEqual(198, log.calls);
    try testing.expectEqualSlices(i128, &.{ 3, 3, 3 }, e.draws[0..e.count]);
}

test "replay every fixed length through 96 and ignore a trailing integer" {
    const lo = std.math.minInt(i32);
    const hi = std.math.maxInt(i32);
    var records = tape.Records{};
    for (0..96) |i| records.append(.{ .integer = if (i % 2 == 0) lo else hi });
    records.append(.{ .integer = hi + 1 });
    var buf: tape.Buffer = undefined;
    const blob = records.encode(&buf);
    const opts = Settings{ .seed = 0 };
    var p = Program{ .kind = .list, .bounds = .{ .lo = lo, .hi = hi } };
    var sum: i128 = 0;
    for (0..97) |n| {
        p.minimum = n;
        p.maximum = n;
        if (n > 0) sum += records.items[n - 1].integer;
        p.fail_at = sum;
        const e = try replayBlob(p, opts, blob);
        try testing.expectEqual(n, e.count);
        for (e.draws[0..n], 0..) |v, i| try testing.expectEqual(records.items[i].integer, v);
        p.fail_at = sum + 1;
        try testing.expectEqual(Verdict.pass, (try replayEvent(p, opts, blob)).verdict);
    }
    p.minimum = 97;
    p.maximum = 97;
    try testing.expectError(error.InvalidReplay, replayEvent(p, opts, blob));
    p.minimum = 129;
    p.maximum = 129;
    try testing.expectError(error.Unsupported, replayEvent(p, opts, blob));
}

test "replay 128 marked readings and drop the final credit" {
    const saved = "AXic7cixCQAgAMTAPFi5tG7+guASklThEkiYg9t+33bpuq7rnzsHb/QHEw==";
    const shorter = "AXic7cjBCQAgDMXQFDy5tG7+BaFLlOQUXoAq9uJ3+5McXdd1faDzABz6BIQ=";
    const opts = Settings{ .seed = 0 };
    var p = Program{
        .kind = .list,
        .maximum = 128,
        .bounds = .{ .lo = std.math.minInt(i32), .hi = std.math.maxInt(i32) },
        .fail_at = -64,
    };
    try testing.expectError(error.Unsupported, check(testing.allocator, p, opts));
    const all = try replayBlob(p, opts, saved);
    try testing.expectEqual(128, all.count);
    for (all.draws[0..all.count], 0..) |x, i| try testing.expectEqual(if (i % 2 == 0) p.bounds.lo else p.bounds.hi, x);
    var output: tape.Buffer = undefined;
    try testing.expectEqualStrings(saved, encodeEvent(p, all, &output));
    p.maximum = 127;
    const prefix = try replayEvent(p, opts, saved);
    try testing.expectEqual(127, prefix.count);
    try testing.expectEqual(Verdict.pass, prefix.verdict);
    try testing.expectEqualStrings(shorter, encodeEvent(p, prefix, &output));
    p.maximum = 129;
    try testing.expectError(error.Unsupported, replayEvent(p, opts, saved));
}

test "a wide replay maximum does not force a long counted sequence" {
    var p = Program{ .kind = .counted, .bounds = .{ .lo = 0, .hi = 2147483647 }, .fail_at = 2, .sized = true };
    const opts = Settings{ .seed = 0 };
    try testing.expectError(error.Unsupported, p.validate());
    var buf: tape.Buffer = undefined;
    var records = tape.Records{};
    for ([_]i128{ 2, 1, 1073741823 }) |value| records.append(.{ .integer = value });
    const event = try replayBlob(p, opts, records.encode(&buf));
    try testing.expectEqual(3, event.count);
    try testing.expectEqual(1073741823, event.bounds[1].hi);
    p.bounds.hi = 2147483645;
    try testing.expectError(error.InvalidReplay, replayEvent(p, opts, records.encode(&buf)));
    records.items[0] = .{ .integer = 2147483645 };
    try testing.expectError(error.Unsupported, replayEvent(p, opts, records.encode(&buf)));
    records.items[0] = .{ .integer = 3 };
    try testing.expectError(error.InvalidReplay, replayEvent(p, opts, records.encode(&buf)));
}

test "counted totals exclude the count and spare readings" {
    const blob = "AXicY2EAAi5GIMEEoRghlCKEcgIABPcAlw==";
    var p = Program{ .kind = .counted, .bounds = .{ .lo = 0, .hi = 66 }, .sized = true, .sum_readings = true, .multiple_of = 17, .fail_at = 34 };
    const opts = Settings{ .seed = 0 };
    const e = try replayEvent(p, opts, blob);
    try testing.expectEqualSlices(i128, &.{ 2, 1, 33 }, e.values[0..e.count]);
    try testing.expectEqual(Verdict.fail, e.verdict);
    p.fail_at = 35;
    try testing.expectEqual(Verdict.pass, (try replayEvent(p, opts, blob)).verdict);
    p.multiple_of = 3;
    try testing.expectEqual(Verdict.reject, (try replayEvent(p, opts, blob)).verdict);
    try testing.expectError(error.Unsupported, p.validate());
}

test "a counted total can retain its first failing packet" {
    var p = Program{ .kind = .counted, .bounds = .{ .lo = 0, .hi = 10 }, .sum_readings = true, .shrink_counted = false, .fail_at = 13 };
    const opts = Settings{ .seed = 275, .budget = 1 };
    const e = (try check(testing.allocator, p, opts)).final.?;
    try testing.expectEqualSlices(i128, &.{ 3, 7, 3, 3 }, e.values[0..e.count]);
    p.sized = true;
    try testing.expectEqual(.pass, (try check(testing.allocator, p, opts)).status);
}

test "a counted total can shrink to an empty packet" {
    const p = Program{ .kind = .counted, .bounds = .{ .lo = 0, .hi = 10 }, .sum_readings = true, .fail_at = 0 };
    const e = (try check(testing.allocator, p, .{ .seed = 275, .budget = 1 })).final.?;
    try testing.expectEqualSlices(i128, &.{0}, e.values[0..e.count]);
}

test "a single unit survives a positive packet threshold" {
    const p = Program{ .kind = .counted, .bounds = .{ .lo = 0, .hi = 10 }, .sum_readings = true, .fail_at = 1 };
    const e = (try check(testing.allocator, p, .{ .seed = 38, .budget = 1 })).final.?;
    try testing.expectEqualSlices(i128, &.{ 1, 1 }, e.values[0..e.count]);
    const lowered = (try check(testing.allocator, p, .{ .seed = 275, .budget = 1 })).final.?;
    try testing.expectEqualSlices(i128, &.{ 1, 1 }, lowered.values[0..lowered.count]);
    try testing.expectError(error.Unsupported, check(testing.allocator, p, .{ .seed = 2, .budget = 1 }));
}
