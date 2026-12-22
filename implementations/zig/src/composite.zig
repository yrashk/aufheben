// Structural generators. Bindings only translate recipes and observed values.
const std = @import("std");
const h = @import("hegel.zig");
const Stream = @import("stream.zig");
const tape = @import("tape.zig");
const Allocator = std.mem.Allocator;
const Choice = tape.Choice;

pub const Value = union(enum) {
    integer: i128,
    boolean: bool,
    string: []const u8,
    array: []const Value,
    set: []const Value,
};

pub const Kind = enum { integer, boolean, sample, constant, affine, tuple, branch, sequence, unique, set };

pub const Recipe = struct {
    kind: Kind,
    parts: []const Recipe = &.{},
    values: []const Value = &.{},
    bounds: h.Range = .{ .lo = 0, .hi = 1 },
    minimum: usize = 0,
    maximum: usize = 0,
    scale: i128 = 1,
    offset: i128 = 0,

    fn validate(p: Recipe, depth: usize) !void {
        if (depth > 32 or p.maximum > 1024) return error.Unsupported;
        if (p.bounds.lo > p.bounds.hi or p.minimum > p.maximum) return error.InvalidProgram;
        switch (p.kind) {
            .sample => if (p.values.len == 0) return error.InvalidProgram,
            .branch => if (p.parts.len == 0) return error.InvalidProgram,
            .sequence => if (p.parts.len != 1) return error.InvalidProgram,
            else => {},
        }
        for (p.parts) |part| try part.validate(depth + 1);
    }

    // Sizes and scalar bounds constrain choices, not the generator's label.
    fn sameShape(a: Recipe, b: Recipe) bool {
        if (a.kind != b.kind or a.parts.len != b.parts.len) return false;
        for (a.parts, b.parts) |x, y| if (!x.sameShape(y)) return false;
        return true;
    }
};

pub const Node = struct {
    value: Choice,
    bounds: h.Range = .{ .lo = 0, .hi = 1 },
    probability: f64 = 0.5,
    forced: bool = false,

    fn compatible(a: Node, b: Node) bool {
        return std.meta.activeTag(a.value) == std.meta.activeTag(b.value) and
            std.meta.eql(a.bounds, b.bounds) and a.probability == b.probability;
    }
};

pub const Event = struct {
    phase: h.Phase,
    verdict: h.Verdict,
    value: ?Value,
    nodes: []const Node,

    pub fn encode(e: Event, buf: *tape.Buffer) ![]const u8 {
        if (e.nodes.len > tape.capacity) return error.Unsupported;
        var records = tape.Records{};
        for (e.nodes) |n| records.append(n.value);
        return records.encode(buf);
    }
};

pub const Settings = struct {
    seed: u64 = 0,
    budget: usize = 100,
    suppress_filter: bool = false,
    context: ?*anyopaque = null,
    property: ?*const fn (?*anyopaque, Value) h.Verdict = null,
    observe: ?*const fn (?*anyopaque, Event) anyerror!void = null,
};

const Label = union(enum) {
    generator: *const Recipe,
    raw_integer,
    raw_boolean,

    fn same(a: Label, b: Label) bool {
        if (std.meta.activeTag(a) != std.meta.activeTag(b)) return false;
        return a != .generator or a.generator.sameShape(b.generator.*);
    }
};

const Span = struct {
    start: usize,
    end: usize,
    fn before(_: void, a: Span, b: Span) bool {
        return a.start < b.start or (a.start == b.start and a.end < b.end);
    }
};

const Group = struct { label: Label, spans: std.ArrayList(Span) };
const integerRecipe = Recipe{ .kind = .integer };

const Case = struct {
    alloc: Allocator,
    stream: ?*Stream,
    prefix: []const Choice,
    strict: bool,
    nodes: std.ArrayList(Node),
    groups: std.ArrayList(Group),
    draws: usize = 0,

    fn init(a: Allocator, s: ?*Stream, prefix: []const Choice, strict: bool) Case {
        return .{ .alloc = a, .stream = s, .prefix = prefix, .strict = strict, .nodes = std.ArrayList(Node).init(a), .groups = std.ArrayList(Group).init(a) };
    }
    fn start(c: *Case, label: Label) !usize {
        for (c.groups.items, 0..) |g, i| if (g.label.same(label)) return i;
        try c.groups.append(.{ .label = label, .spans = std.ArrayList(Span).init(c.alloc) });
        return c.groups.items.len - 1;
    }
    fn finish(c: *Case, group: usize, offset: usize) !void {
        const spans = &c.groups.items[group].spans;
        const span = Span{ .start = offset, .end = c.nodes.items.len };
        if (spans.items.len > 0 and std.meta.eql(spans.items[spans.items.len - 1], span)) return;
        try spans.append(span);
    }
    fn next(c: *Case) !?Choice {
        const i = c.nodes.items.len;
        if (i < c.prefix.len) return c.prefix[i];
        if (c.strict) return error.InvalidReplay;
        return null;
    }
    fn integer(c: *Case, bounds: h.Range) !i128 {
        const offset = c.nodes.items.len;
        const group = try c.start(.raw_integer);
        const center = std.math.clamp(@as(i128, 0), bounds.lo, bounds.hi);
        var x = center;
        if (try c.next()) |v| {
            if (v == .integer and v.integer >= bounds.lo and v.integer <= bounds.hi) x = v.integer else if (c.strict) return error.InvalidReplay else if (center < bounds.hi) x += 1 else if (center > bounds.lo) x -= 1;
        } else if (c.stream) |s| x = s.integer(bounds.lo, bounds.hi);
        try c.nodes.append(.{ .value = .{ .integer = x }, .bounds = bounds });
        try c.finish(group, offset);
        return x;
    }
    fn boolean(c: *Case, p: f64, forced: ?bool, marker: bool) !bool {
        const offset = c.nodes.items.len;
        const group = if (!marker) try c.start(.raw_boolean) else null;
        var x = forced orelse false;
        if (try c.next()) |v| {
            if (c.strict and (v != .boolean or (forced != null and v.boolean != x))) return error.InvalidReplay;
            if (forced == null) x = v != .boolean or v.boolean;
        } else if (forced == null) {
            if (c.stream) |s| x = if (marker) s.continueCollection(p) else s.boolean(p);
        }
        try c.nodes.append(.{ .value = .{ .boolean = x }, .forced = forced != null, .probability = p });
        if (group) |g| try c.finish(g, offset);
        return x;
    }
    fn more(c: *Case, p: Recipe, n: usize, duplicates: usize) !bool {
        const stop = duplicates > @max(3, n * 2);
        if (stop and n < p.minimum) return error.Interrupted;
        if (p.minimum == p.maximum) return n < p.maximum;
        const gap: f64 = @floatFromInt(p.maximum - p.minimum);
        const target: f64 = @floatFromInt(@max(5, p.minimum));
        const prob = 1 - 1 / (2 + @min(target, gap / 2));
        return c.boolean(prob, if (n < p.minimum) true else if (stop or n >= p.maximum) false else null, true);
    }
    fn index(c: *Case, n: usize) !usize {
        return @intCast(try c.integer(.{ .lo = 0, .hi = @intCast(n - 1) }));
    }
    fn wrappedInteger(c: *Case, bounds: h.Range) !i128 {
        const group = try c.start(.{ .generator = &integerRecipe });
        const offset = c.nodes.items.len;
        const x = try c.integer(bounds);
        try c.finish(group, offset);
        return x;
    }
    fn draw(c: *Case, p: *const Recipe) anyerror!Value {
        c.draws += 1;
        if (c.draws > 65536) return error.Unsupported;
        const group = try c.start(.{ .generator = p });
        const offset = c.nodes.items.len;
        const value: Value = switch (p.kind) {
            .integer => .{ .integer = try c.integer(p.bounds) },
            .boolean => .{ .boolean = try c.boolean(0.5, null, false) },
            .sample => p.values[try c.index(p.values.len)],
            .constant => .{ .integer = p.offset },
            .affine => blk: {
                const x = try c.wrappedInteger(p.bounds);
                break :blk .{ .integer = std.math.cast(i128, @as(i256, x) * p.scale + p.offset) orelse return error.Unsupported };
            },
            .branch => try c.draw(&p.parts[try c.index(p.parts.len)]),
            .tuple => blk: {
                const fields = try c.alloc.alloc(Value, p.parts.len);
                for (p.parts, fields) |*part, *field| field.* = try c.draw(part);
                break :blk .{ .array = fields };
            },
            .sequence, .set, .unique => blk: {
                var fields = std.ArrayList(Value).init(c.alloc);
                var seen = std.AutoHashMap(i128, void).init(c.alloc);
                var duplicates: usize = 0;
                while (try c.more(p.*, fields.items.len, duplicates)) {
                    if (p.kind == .sequence) {
                        try fields.append(try c.draw(&p.parts[0]));
                    } else {
                        const n = try c.wrappedInteger(p.bounds);
                        if ((try seen.getOrPut(n)).found_existing) {
                            duplicates += 1;
                            continue;
                        }
                        try fields.append(.{ .integer = n });
                    }
                }
                if (p.kind == .set) {
                    std.mem.sort(Value, fields.items, {}, struct {
                        fn less(_: void, a: Value, b: Value) bool {
                            return a.integer < b.integer;
                        }
                    }.less);
                    break :blk .{ .set = fields.items };
                }
                break :blk .{ .array = fields.items };
            },
        };
        try c.finish(group, offset);
        return value;
    }
    fn run(c: *Case, p: *const Recipe, settings: Settings, phase: h.Phase) !Event {
        const value: ?Value = c.draw(p) catch |err| switch (err) {
            error.Interrupted => null,
            else => return err,
        };
        const verdict: h.Verdict = if (value) |v| if (settings.property) |f| f(settings.context, v) else .pass else .interrupted;
        const event = Event{ .phase = phase, .verdict = verdict, .value = value, .nodes = c.nodes.items };
        if (settings.observe) |observe| try observe(settings.context, event);
        return event;
    }
};

fn choices(a: Allocator, nodes: []const Node) ![]Choice {
    const result = try a.alloc(Choice, nodes.len);
    for (result, nodes) |*out, node| out.* = node.value;
    return result;
}

fn contains(seen: []const []const Choice, candidate: []const Choice) bool {
    outer: for (seen) |prior| {
        if (prior.len != candidate.len) continue;
        for (prior, candidate) |x, y| if (!std.meta.eql(x, y)) continue :outer;
        return true;
    }
    return false;
}

const Copies = struct {
    remaining: usize = 0,
    groups: []const Group = &.{},
    nodes: []const Node = &.{},
    source: []const Choice = &.{},

    fn prepare(m: *Copies, c: Case, values: []const Choice) void {
        var n: usize = 0;
        for (c.groups.items) |g| {
            if (g.spans.items.len < 2) continue;
            std.mem.sort(Span, g.spans.items, {}, Span.before);
            c.groups.items[n] = g;
            n += 1;
        }
        m.* = .{ .groups = c.groups.items[0..n], .nodes = c.nodes.items, .source = values, .remaining = if (n == 0) 0 else 5 };
    }
    fn propose(m: *Copies, alloc: Allocator, root: *Stream, seen: []const []const Choice) !?[]const Choice {
        while (m.remaining > 0) {
            m.remaining -= 1;
            const spans = m.groups[root.index(m.groups.len)].spans.items;
            const i = root.index(spans.len);
            const other = root.index(spans.len - 1);
            const j = other + @as(usize, @intFromBool(other >= i));
            const a = spans[@min(i, j)];
            const b = spans[@max(i, j)];
            if (a.start == a.end or b.start == b.end or !m.nodes[a.start].compatible(m.nodes[b.start])) continue;
            const xs = m.source;
            const candidate = if (b.end <= a.end)
                try std.mem.concat(alloc, Choice, &.{ xs[0..b.start], xs[a.start..] })
            else blk: {
                const donor = if (root.word() >> 63 != 0) xs[a.start..a.end] else xs[b.start..b.end];
                break :blk try std.mem.concat(alloc, Choice, &.{ xs[0..a.start], donor, xs[a.end..b.start], donor, xs[b.end..] });
            };
            if (!contains(seen, candidate)) return candidate;
        }
        return null;
    }
};

/// Observers borrow values and nodes only during the callback.
pub fn check(allocator: Allocator, p: Recipe, settings: Settings) !h.Status {
    try p.validate(0);
    if (settings.budget == 0) return error.InvalidBudget;
    var history = std.heap.ArenaAllocator.init(allocator);
    defer history.deinit();
    var seen = std.ArrayList([]const Choice).init(history.allocator());
    var scratch = std.heap.ArenaAllocator.init(allocator);
    defer scratch.deinit();
    const a = scratch.allocator();
    var valid: usize = 0;
    var invalid: usize = 0;
    var copies = Copies{};
    var root = Stream.root(settings.seed);
    while (valid < settings.budget) {
        const prefix = try copies.propose(a, &root, seen.items);
        if (prefix == null) _ = scratch.reset(.retain_capacity);
        var child = if (valid + invalid == 0 and settings.budget > 1) null else @as(?Stream, root.child());
        var c = Case.init(a, if (child) |*s| s else null, prefix orelse &.{}, false);
        const event = try c.run(&p, settings, .generate);
        const values = try choices(history.allocator(), event.nodes);
        try seen.append(values);
        switch (event.verdict) {
            .pass => {
                if (values.len == 0) break;
                valid += 1;
                if (valid >= 10 and prefix == null) copies.prepare(c, values);
            },
            .reject, .interrupted => {
                invalid += 1;
                if (valid < 10 and invalid >= 50 and !settings.suppress_filter) return .health_check;
                if (invalid > 458 + 100 * valid) return if (valid == 0) .unsatisfiable else .pass;
            },
            .fail => {
                for (0..6) |i| {
                    var confirm = Case.init(a, null, values, true);
                    if ((try confirm.run(&p, settings, if (i < 5) .unreported else .final)).verdict != .fail) return error.UnstableFailure;
                }
                return .fail;
            },
        }
    }
    return .pass;
}

/// The returned event is valid for the lifetime of the caller's arena.
pub fn replay(arena: Allocator, p: Recipe, settings: Settings, blob: []const u8) !Event {
    try p.validate(0);
    const records = try tape.read(blob);
    var c = Case.init(arena, null, records.items[0..records.len], true);
    return c.run(&p, settings, .final);
}

test "empty sequences at distinct offsets affect span selection" {
    const empty = Recipe{ .kind = .sequence, .parts = &.{.{ .kind = .boolean }} };
    const pair = Recipe{ .kind = .tuple, .parts = &.{ .{ .kind = .boolean }, .{ .kind = .boolean } } };
    const p = Recipe{ .kind = .tuple, .parts = &.{ empty, pair, empty } };
    const Watch = struct {
        fn observe(ctx: ?*anyopaque, e: Event) !void {
            const count: *usize = @ptrCast(@alignCast(ctx.?));
            count.* += 1;
            if (count.* != 11) return;
            const fields = e.value.?.array;
            try std.testing.expect(fields[0].array.len == 0 and fields[2].array.len == 0);
            try std.testing.expect(e.nodes.len == 2);
            for (fields[1].array) |b| try std.testing.expect(!b.boolean);
        }
    };
    var count: usize = 0;
    try std.testing.expectEqual(h.Status.pass, try check(std.testing.allocator, p, .{ .seed = 635340061526619149, .budget = 11, .context = &count, .observe = Watch.observe }));
    try std.testing.expectEqual(11, count);
}

test "uniqueness retries preserve evidence and interrupt impossible minima" {
    const Watch = struct {
        valid: usize = 0,
        interrupted: usize = 0,
        fn property(ctx: ?*anyopaque, v: Value) h.Verdict {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.valid += 1;
            if (v.array.len < 2 or v.array.len > 4) return .fail;
            for (v.array, 0..) |x, i| for (v.array[0..i]) |y| {
                if (x.integer == y.integer) return .fail;
            };
            return .pass;
        }
        fn observe(ctx: ?*anyopaque, e: Event) !void {
            if (e.verdict != .interrupted) return;
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.interrupted += 1;
            try std.testing.expect(e.value == null and e.nodes.len == 10);
            for (0..5) |i| {
                try std.testing.expect(e.nodes[2 * i].forced and e.nodes[2 * i].value.boolean);
                try std.testing.expectEqual(e.nodes[1].value.integer, e.nodes[2 * i + 1].value.integer);
            }
        }
    };
    var watch = Watch{};
    const settings = Settings{ .seed = 17, .budget = 32, .property = Watch.property, .observe = Watch.observe, .context = &watch };
    var p = Recipe{ .kind = .unique, .bounds = .{ .lo = 0, .hi = 3 }, .minimum = 2, .maximum = 5 };
    try std.testing.expectEqual(h.Status.pass, try check(std.testing.allocator, p, settings));
    try std.testing.expect(watch.valid == 32 and watch.interrupted > 0);
    watch = .{};
    p.bounds.hi = 0;
    try std.testing.expectEqual(h.Status.health_check, try check(std.testing.allocator, p, settings));
    try std.testing.expect(watch.valid == 0 and watch.interrupted == 50);
}

test "branch failure confirms, replays and changes verdict with the predicate" {
    const Watch = struct {
        buffer: tape.Buffer = undefined,
        blob: []const u8 = "",
        confirmations: usize = 0,
        fn fail(_: ?*anyopaque, v: Value) h.Verdict {
            return if (!v.boolean) .fail else .pass;
        }
        fn observe(ctx: ?*anyopaque, e: Event) !void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            if (e.phase == .unreported) self.confirmations += 1;
            if (e.phase == .final) self.blob = try e.encode(&self.buffer);
        }
    };
    var watch = Watch{};
    const p = Recipe{ .kind = .branch, .parts = &.{ .{ .kind = .boolean }, .{ .kind = .boolean } } };
    try std.testing.expectEqual(h.Status.fail, try check(std.testing.allocator, p, .{ .context = &watch, .property = Watch.fail, .observe = Watch.observe }));
    try std.testing.expectEqual(5, watch.confirmations);
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const e = try replay(a, p, .{ .property = Watch.fail }, watch.blob);
    try std.testing.expectEqual(h.Verdict.fail, e.verdict);
    var buf: tape.Buffer = undefined;
    try std.testing.expectEqualStrings(watch.blob, try e.encode(&buf));
    try std.testing.expectEqual(h.Verdict.pass, (try replay(a, p, .{}, watch.blob)).verdict);
    var truncated = tape.Records{};
    truncated.append(.{ .integer = 0 });
    try std.testing.expectError(error.InvalidReplay, replay(a, p, .{}, truncated.encode(&buf)));
    try std.testing.expectError(error.InvalidReplay, replay(a, .{ .kind = .branch, .parts = &.{integerRecipe} }, .{}, watch.blob));
}

test "generated prefixes repair stale choices while replay enforces constraints" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_]Choice{ .{ .boolean = false }, .{ .integer = 42 } }) |x| {
        var generated = Case.init(a, null, &.{x}, false);
        try std.testing.expectEqual(1, (try generated.draw(&integerRecipe)).integer);
        var strict = Case.init(a, null, &.{x}, true);
        try std.testing.expectError(error.InvalidReplay, strict.draw(&integerRecipe));
    }
    var marker = Case.init(a, null, &.{.{ .boolean = false }}, true);
    try std.testing.expectError(error.InvalidReplay, marker.draw(&.{ .kind = .sequence, .parts = &.{integerRecipe}, .minimum = 1, .maximum = 2 }));
}
