// Structural generators. Bindings only translate recipes and observed values.
const std = @import("std");
const networks = @import("networks.zig");
const h = @import("hegel.zig");
const Stream = @import("stream.zig");
const tape = @import("tape.zig");
const Allocator = std.mem.Allocator;
const Choice = tape.Choice;

pub const Value = union(enum) {
    ipv4: u32,
    ipv6: u128,
    uuid: u128,
    integer: i128,
    boolean: bool,
    string: []const u8,
    array: []const Value,
    set: []const Value,
};

pub const Kind = enum { integer, boolean, weighted, sample, constant, affine, tuple, branch, sequence, unique, set, tree, ipv4, ipv6, uuid };

pub const Recipe = struct {
    kind: Kind,
    probability: f64 = 0.5,
    parts: []const Recipe = &.{},
    values: []const Value = &.{},
    bounds: h.Range = .{ .lo = 0, .hi = 1 },
    subnet: ?struct { base: u32, prefix: u6 } = null,
    mixed: bool = false,
    version: u8 = 0,
    allow_nil: bool = false,
    max_depth: usize = 0,
    max_leaves: usize = 1,
    minimum: usize = 0,
    maximum: usize = 0,
    scale: i128 = 1,
    offset: i128 = 0,

    fn validate(p: Recipe, depth: usize) !void {
        if (depth > 32 or p.maximum > 1024) return error.Unsupported;
        if (p.bounds.lo > p.bounds.hi or p.minimum > p.maximum) return error.InvalidProgram;
        switch (p.kind) {
            .ipv4 => if (p.subnet) |net| {
                if (net.prefix > 32 or net.base & mask(32 - net.prefix) != 0) return error.InvalidProgram;
            },
            .uuid => if (p.version > 5 or (p.allow_nil and p.version != 0)) return error.InvalidProgram,
            .tree => {
                if (p.parts.len != 1 or p.max_leaves == 0) return error.InvalidProgram;
                if (p.max_depth > 64) return error.Unsupported;
            },
            .weighted => if (!(p.probability >= 0 and p.probability <= 1)) return error.InvalidProgram,
            .sample => if (p.values.len == 0) return error.InvalidProgram,
            .branch => if (p.parts.len == 0) return error.InvalidProgram,
            .sequence => if (p.parts.len != 1) return error.InvalidProgram,
            else => {},
        }
        for (p.parts) |part| try part.validate(depth + 1);
    }

    // Sizes and scalar bounds constrain choices, not the generator's label.
    fn spanKind(p: Recipe) Kind {
        // Weight is a choice constraint. Both Boolean constructors share
        // the generator span label, including when comparing tuple shapes.
        return if (p.kind == .weighted) .boolean else p.kind;
    }

    fn sameShape(a: Recipe, b: Recipe) bool {
        if (a.spanKind() != b.spanKind() or a.parts.len != b.parts.len) return false;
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
    tree_pair,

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

fn mask(bits: u7) u128 {
    return (@as(u128, 1) << bits) - 1;
}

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
        const x = try c.integerField(bounds);
        try c.finish(group, offset);
        return x;
    }
    // A component is observable but is not individually eligible for copying.
    fn integerField(c: *Case, bounds: h.Range) !i128 {
        const center = std.math.clamp(@as(i128, 0), bounds.lo, bounds.hi);
        var x = center;
        if (try c.next()) |v| {
            if (v == .integer and v.integer >= bounds.lo and v.integer <= bounds.hi) x = v.integer else if (c.strict) return error.InvalidReplay else if (center < bounds.hi) x += 1 else if (center > bounds.lo) x -= 1;
        } else if (c.stream) |s| x = s.integer(bounds.lo, bounds.hi);
        try c.nodes.append(.{ .value = .{ .integer = x }, .bounds = bounds });
        return x;
    }
    fn component(c: *Case, high: u128) !u128 {
        return @intCast(try c.integerField(.{ .lo = 0, .hi = @intCast(high) }));
    }
    fn words(c: *Case) !u128 {
        const high = try c.component(mask(64));
        return high << 64 | try c.component(mask(64));
    }
    fn address(c: *Case, v4: bool) !Value {
        var bits: u128 = 0;
        if (try c.component(1) == 1) {
            const nets = if (v4) networks.v4[0..] else networks.v6[0..];
            const net = nets[@intCast(try c.component(nets.len - 1))];
            bits = net.base + try c.component(mask(net.bits));
        } else if (v4) {
            for (0..4) |_| bits = bits << 8 | try c.component(255);
        } else bits = try c.words();
        return if (v4) .{ .ipv4 = @intCast(bits) } else .{ .ipv6 = bits };
    }
    fn uuid(c: *Case, p: *const Recipe) !u128 {
        if (p.allow_nil and try c.flag(0.1, null, false)) return 0;
        const bits = try c.words();
        if (p.version == 0) return @max(1, bits);
        const reserved = (@as(u128, 15) << 76) | (@as(u128, 3) << 62);
        return (bits & ~reserved) | (@as(u128, p.version) << 76) | (@as(u128, 2) << 62);
    }
    fn boolean(c: *Case, p: f64, forced: ?bool, marker: bool) !bool {
        const offset = c.nodes.items.len;
        const group = if (!marker) try c.start(.raw_boolean) else null;
        const x = try c.flag(p, forced, marker);
        if (group) |g| try c.finish(g, offset);
        return x;
    }
    fn flag(c: *Case, p: f64, forced: ?bool, marker: bool) !bool {
        var x = forced orelse false;
        if (try c.next()) |v| {
            if (c.strict and (v != .boolean or (forced != null and v.boolean != x))) return error.InvalidReplay;
            if (forced == null) x = v != .boolean or v.boolean;
        } else if (forced == null) {
            if (c.stream) |s| x = if (marker) s.continueCollection(p) else s.boolean(p);
        }
        try c.nodes.append(.{ .value = .{ .boolean = x }, .forced = forced != null, .probability = p });
        return x;
    }
    // Target selection uses a uniform 64-bit word rather than the ordinary
    // edge-biased integer sampler. It has no enclosing integer generator.
    fn treeTarget(c: *Case, limit: usize) !usize {
        const group = try c.start(.raw_integer);
        const offset = c.nodes.items.len;
        var target: usize = 2;
        if (try c.next()) |v| {
            if (v == .integer and v.integer >= 2 and v.integer <= limit) {
                target = @intCast(v.integer);
            } else if (c.strict) return error.InvalidReplay else target = @min(3, limit);
        } else if (c.stream) |s| {
            const n: u64 = limit - 1;
            const product = @as(u128, s.word()) * n;
            const low: u64 = @truncate(product);
            target += @intCast(product >> 64);
            if (low > 0 -% n and low +% @as(u64, @intCast((@as(u128, s.word()) * n) >> 64)) < low)
                target += 1;
        }
        try c.nodes.append(.{ .value = .{ .integer = target }, .bounds = .{ .lo = 2, .hi = limit } });
        try c.finish(group, offset);
        return target;
    }

    // A forced tree flag occupies its own slot without consulting its input.
    // A complete attempt's retry marker consumes no additional random word.
    fn treeFlag(c: *Case, probability: f64, forced: bool, proposed: ?bool) !bool {
        const group = try c.start(.raw_boolean);
        const offset = c.nodes.items.len;
        var value = false;
        if (!forced) {
            if (try c.next()) |v| {
                if (c.strict and v != .boolean) return error.InvalidReplay;
                value = v != .boolean or v.boolean;
            } else if (c.stream) |s| value = proposed orelse s.boolean(probability);
        }
        try c.nodes.append(.{ .value = .{ .boolean = value }, .forced = forced, .probability = probability });
        try c.finish(group, offset);
        return value;
    }

    fn tree(c: *Case, p: *const Recipe) !Value {
        const target = if (p.max_leaves >= 2 and try c.treeFlag(0.75, false, null)) try c.treeTarget(p.max_leaves) else 1;
        var retries: usize = 0;
        for (0..9) |i| {
            const goal: f64 = @floatFromInt(@max(1, target >> @intCast(i)));
            var attempt = TreeAttempt.init(p, goal, i);
            const result = try attempt.subtree(c, 0) orelse continue;
            var reachable: f64 = 1;
            if (p.max_depth > 0) for (0..p.max_depth + 1) |_| {
                if (2 * reachable >= goal) break;
                reachable = TreeAttempt.grow(reachable);
            };
            const retry = 2 * @as(f64, @floatFromInt(attempt.used)) < goal and goal <= 2 * reachable;
            if (!try c.treeFlag(0.5, retries >= 2, retry)) return result;
            retries += 1;
        }
        return error.Interrupted;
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
            .ipv4 => if (p.subnet) |net| .{ .ipv4 = @intCast(try c.integerField(.{ .lo = net.base, .hi = @intCast(net.base + mask(32 - net.prefix)) })) } else try c.address(true),
            .ipv6 => try c.address(p.mixed and try c.component(1) == 0),
            .uuid => .{ .uuid = try c.uuid(p) },
            .tree => try c.tree(p),
            .integer => .{ .integer = try c.integer(p.bounds) },
            .boolean => .{ .boolean = try c.boolean(0.5, null, false) },
            .weighted => blk: {
                const q = p.probability;
                const forced: ?bool = if (q == 0 or q == 1) q == 1 else null;
                break :blk .{ .boolean = try c.boolean(q, forced, false) };
            },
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

// A branch has exactly two children. Build a probability profile by adding
// high-growth levels until the target is reachable, then interpolating the
// transition level. The depth limit always forces a leaf.
const TreeAttempt = struct {
    p: *const Recipe,
    used: usize = 0,
    boundary: usize,
    middle: f64,
    tail: f64,

    fn grow(n: f64) f64 {
        return (1 - @as(f64, 0.95)) + 1.9 * n;
    }
    fn init(p: *const Recipe, goal: f64, i: usize) TreeAttempt {
        const tail = 1 / @as(f64, @floatFromInt(3 + 2 * i));
        var low = (1 - tail) / (1 - 2 * tail);
        var boundary: usize = 0;
        while (boundary < p.max_depth and grow(low) < goal) : (boundary += 1)
            low = grow(low);
        const high = grow(low);
        const middle = if (high <= goal) 0.95 else if (low >= goal) tail else tail + (0.95 - tail) * ((goal - low) / (high - low));
        return .{ .p = p, .boundary = boundary, .middle = middle, .tail = tail };
    }

    // Null abandons an attempt without discarding its decisions or spans.
    fn subtree(t: *TreeAttempt, c: *Case, depth: usize) anyerror!?Value {
        const forced = depth >= t.p.max_depth;
        const probability = if (forced) 0 else if (depth < t.boundary) 0.95 else if (depth == t.boundary) t.middle else t.tail;
        if (!try c.treeFlag(probability, forced, null)) {
            if (t.used == t.p.max_leaves) return null;
            t.used += 1;
            return try c.draw(&t.p.parts[0]);
        }
        const pair = try c.start(.tree_pair);
        const start = c.nodes.items.len;
        const fields = try c.alloc.alloc(Value, 2);
        for (fields) |*field| {
            const child = try c.start(.{ .generator = t.p });
            const offset = c.nodes.items.len;
            const result = try t.subtree(c, depth + 1);
            try c.finish(child, offset);
            field.* = result orelse {
                try c.finish(pair, start);
                return null;
            };
        }
        try c.finish(pair, start);
        return Value{ .array = fields };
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

test "binary tree preserves completed retries and reports the surviving pair" {
    const p = Recipe{ .kind = .tree, .max_depth = 2, .max_leaves = 11, .parts = &.{.{ .kind = .integer, .bounds = .{ .lo = -3, .hi = 3 } }} };
    const blob = "AXic42ZgYGBkZOBiBNLsQALM+McIAlAOM4zBwMgAACD9AUo=";
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const Property = struct {
        fn checkPair(_: ?*anyopaque, v: Value) h.Verdict {
            return if (v == .array and v.array[0].integer == 3 and v.array[1].integer == 0) .fail else .pass;
        }
    };
    const e = try replay(arena.allocator(), p, .{ .property = Property.checkPair }, blob);
    try std.testing.expectEqual(h.Verdict.fail, e.verdict);
    try std.testing.expectEqual(11, e.nodes.len);
    try std.testing.expectEqual(-2, e.nodes[3].value.integer);
    try std.testing.expect(e.nodes[4].value.boolean);
    try std.testing.expectEqual(h.Verdict.pass, (try replay(arena.allocator(), p, .{}, blob)).verdict);
}

test "binary tree forced flags consume damaged positions and restore missing third stop" {
    const p = Recipe{ .kind = .tree, .parts = &.{.{ .kind = .integer, .bounds = .{ .lo = 1, .hi = 3 } }} };
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var input = tape.Records{};
    var buf: tape.Buffer = undefined;
    for (1..4) |n| {
        input.append(.{ .integer = 2 });
        input.append(.{ .integer = n });
        if (n < 3) {
            try std.testing.expectError(error.InvalidReplay, replay(arena.allocator(), p, .{}, input.encode(&buf)));
            input.append(.{ .boolean = true });
        }
    }
    const e = try replay(arena.allocator(), p, .{}, input.encode(&buf));
    try std.testing.expectEqual(3, e.value.?.integer);
    try std.testing.expectEqual(9, e.nodes.len);
    for ([_]usize{ 0, 3, 6, 8 }) |i| try std.testing.expect(e.nodes[i].forced and !e.nodes[i].value.boolean);
    input.append(.{ .boolean = true });
    const stale = try replay(arena.allocator(), p, .{}, input.encode(&buf));
    try std.testing.expectEqualDeep(e.nodes, stale.nodes);
}

test "tree root span preserves mutation order through discarded attempts" {
    const p = Recipe{ .kind = .tree, .max_depth = 1, .max_leaves = 127, .parts = &.{.{ .kind = .integer, .bounds = .{ .lo = 1, .hi = 1 } }} };
    const Watch = struct {
        fn observe(ctx: ?*anyopaque, e: Event) !void {
            const count: *usize = @ptrCast(@alignCast(ctx.?));
            count.* += 1;
            if (count.* == 12) {
                try std.testing.expectEqual(1, e.value.?.integer);
                try std.testing.expect(!e.nodes[0].value.boolean);
            }
        }
    };
    var count: usize = 0;
    const status = try check(std.testing.allocator, p, .{ .seed = 3812040369152456223, .budget = 12, .context = &count, .observe = Watch.observe });
    try std.testing.expectEqual(h.Status.pass, status);
    try std.testing.expectEqual(12, count);
}

test "64-leaf tree survives a full tape round trip" {
    const Full = struct {
        fn append(input: *tape.Records, depth: usize) void {
            input.append(.{ .boolean = depth > 0 });
            if (depth == 0) {
                input.append(.{ .integer = 0 });
                return;
            }
            append(input, depth - 1);
            append(input, depth - 1);
        }
    };
    const p = Recipe{ .kind = .tree, .max_depth = 6, .max_leaves = 64, .parts = &.{integerRecipe} };
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var input = tape.Records{};
    var buf: tape.Buffer = undefined;
    input.append(.{ .boolean = true });
    input.append(.{ .integer = 64 });
    Full.append(&input, 6);
    input.append(.{ .boolean = false });
    const e = try replay(arena.allocator(), p, .{}, input.encode(&buf));
    try std.testing.expectEqual(194, e.nodes.len);
    const second = try replay(arena.allocator(), p, .{}, try e.encode(&buf));
    try std.testing.expectEqualDeep(e.nodes, second.nodes);
}

test "address components do not become copy candidates after ten successes" {
    const Watch = struct {
        fn observe(ctx: ?*anyopaque, e: Event) !void {
            const n: *usize = @ptrCast(@alignCast(ctx.?));
            n.* += 1;
            if (n.* == 11) try std.testing.expectEqual(@as(u32, 0x07ec267f), e.value.?.ipv4);
        }
    };
    var n: usize = 0;
    try std.testing.expectEqual(h.Status.pass, try check(std.testing.allocator, .{ .kind = .ipv4 }, .{ .seed = 6260705749513799524, .budget = 11, .observe = Watch.observe, .context = &n }));
    try std.testing.expectEqual(11, n);
}

test "network bounds and UUID masks survive failure replay" {
    const Watch = struct {
        buf: tape.Buffer = undefined,
        blob: []const u8 = "",
        fn observe(ctx: ?*anyopaque, e: Event) !void {
            const w: *@This() = @ptrCast(@alignCast(ctx.?));
            if (e.phase == .final) w.blob = try e.encode(&w.buf);
        }
        fn predicate(_: ?*anyopaque, v: Value) h.Verdict {
            const x = v.array;
            return if (x[0].ipv4 >> 8 == 0xc00002 and x[2].uuid >> 76 & 15 == 4 and x[2].uuid >> 62 & 3 == 2) .fail else .pass;
        }
    };
    var w = Watch{};
    const p = Recipe{ .kind = .tuple, .parts = &.{
        .{ .kind = .ipv4, .subnet = .{ .base = 0xc0000200, .prefix = 24 } },
        .{ .kind = .ipv6 },
        .{ .kind = .uuid, .version = 4 },
    } };
    try std.testing.expectEqual(h.Status.fail, try check(std.testing.allocator, p, .{ .seed = 1452045, .budget = 1, .property = Watch.predicate, .observe = Watch.observe, .context = &w }));
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const event = try replay(arena.allocator(), p, .{ .property = Watch.predicate }, w.blob);
    try std.testing.expectEqual(h.Verdict.fail, event.verdict);
    try std.testing.expectEqual(h.Verdict.pass, (try replay(arena.allocator(), p, .{}, w.blob)).verdict);
    var buf: tape.Buffer = undefined;
    try std.testing.expectEqualStrings(w.blob, try event.encode(&buf));
    try std.testing.expectError(error.InvalidProgram, check(std.testing.allocator, .{ .kind = .uuid, .version = 1, .allow_nil = true }, .{}));
}

test "nested weighted flags record forced choices without consuming random words" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const pair = Recipe{ .kind = .tuple, .parts = &.{
        .{ .kind = .boolean },
        .{ .kind = .weighted, .probability = 0.25 },
    } };
    const recipe = Recipe{ .kind = .tuple, .parts = &.{
        .{ .kind = .weighted, .probability = 0 },
        .{ .kind = .weighted, .probability = 1 },
        pair,
    } };
    try recipe.validate(0);
    for (0..32) |seed| {
        var random = Stream.root(seed);
        var reference = random;
        var c = Case.init(arena.allocator(), &random, &.{}, false);
        const fields = (try c.draw(&recipe)).array;
        try std.testing.expect(!fields[0].boolean and fields[1].boolean);
        try std.testing.expectEqual(reference.boolean(0.5), fields[2].array[0].boolean);
        try std.testing.expectEqual(reference.boolean(0.25), fields[2].array[1].boolean);
        try std.testing.expectEqual(reference.word(), random.word());
        try std.testing.expectEqual(4, c.nodes.items.len);
        for (c.nodes.items, [_]f64{ 0, 1, 0.5, 0.25 }, 0..) |node, q, i| {
            try std.testing.expectEqual(q, node.probability);
            try std.testing.expectEqual(i < 2, node.forced);
        }
    }
    var strict = Case.init(arena.allocator(), null, &.{.{ .boolean = true }}, true);
    try std.testing.expectError(error.InvalidReplay, strict.draw(&recipe));
    const invalid = Recipe{ .kind = .weighted, .probability = std.math.nan(f64) };
    try std.testing.expectError(error.InvalidProgram, invalid.validate(0));
}

test "weighted and fair flags share a generator label at the first copy attempt" {
    const Watch = struct {
        fn observe(ctx: ?*anyopaque, event: Event) !void {
            const n: *usize = @ptrCast(@alignCast(ctx.?));
            n.* += 1;
            if (n.* == 11) {
                const fields = event.value.?.array;
                try std.testing.expect(!fields[0].boolean);
                try std.testing.expect(!fields[1].array[0].boolean);
                try std.testing.expect(!fields[1].array[1].boolean);
            }
        }
    };
    const fair = Recipe{ .kind = .boolean };
    const forced = Recipe{ .kind = .weighted, .probability = 0 };
    const pair = Recipe{ .kind = .tuple, .parts = &.{ fair, fair } };
    const nested = Recipe{ .kind = .tuple, .parts = &.{ forced, pair } };
    var n: usize = 0;
    const status = try check(std.testing.allocator, nested, .{ .seed = 0, .budget = 11, .context = &n, .observe = Watch.observe });
    try std.testing.expectEqual(h.Status.pass, status);
    try std.testing.expectEqual(11, n);
}
