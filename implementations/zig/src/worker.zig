const std = @import("std");
const h = @import("hegel.zig");
const tape = @import("tape.zig");
const J = std.json.Value;
const Allocator = std.mem.Allocator;
const eq = struct {
    fn same(a: []const u8, b: []const u8) bool {
        return std.mem.eql(u8, a, b);
    }
}.same;
fn get(v: J, name: []const u8) J {
    return if (v == .object) v.object.get(name) orelse .null else .null;
}
fn str(v: J) ![]const u8 {
    return if (v == .string) v.string else error.InvalidString;
}
fn int(v: J) !i128 {
    return parseInteger(i128, v);
}
fn parseInteger(comptime T: type, v: J) !T {
    if (v == .integer) return v.integer;
    if (v != .array or v.array.items.len != 2 or !eq(try str(v.array.items[0]), "integer")) return error.InvalidInteger;
    const text = try str(v.array.items[1]);
    const n = std.fmt.parseInt(T, text, 10) catch return error.Unsupported;
    var buf: [331]u8 = undefined;
    if (@abs(n) < 1 << 63 or !eq(text, decimal(n, &buf))) return error.InvalidInteger;
    return n;
}
fn flag(v: J) bool {
    return v == .bool and v.bool;
}
fn number(v: J) !f64 {
    return switch (v) {
        .integer => @floatFromInt(v.integer),
        .float => v.float,
        else => error.InvalidNumber,
    };
}

fn parseProgram(a: Allocator, v: J) anyerror!h.Program {
    const name = try str(get(v, "kind"));
    const sum_readings = eq(name, "counted-sum");
    const kind: h.Kind = if (eq(name, "sequence")) .list else if (sum_readings) .counted else std.meta.stringToEnum(h.Kind, name) orelse return error.Unsupported;
    var p = h.Program{ .kind = kind, .sum_readings = sum_readings };
    if (kind == .filter) p.divisor = try int(get(v, "divisor"));
    if (kind == .weighted) p.p = try number(get(v, "p"));
    if (p.positional()) {
        const values = get(v, "values");
        if (values != .array) return error.InvalidProgram;
        p.population = values.array.items.len;
        if (kind == .dict) {
            for (values.array.items, 0..) |key, i| {
                const name_key = try str(key);
                for (values.array.items[0..i]) |prior| if (eq(name_key, try str(prior))) return error.Unsupported;
            }
        }
        if (kind == .subsequence or kind == .dict) {
            p.minimum = std.math.cast(usize, try int(get(v, "minimum"))) orelse return error.InvalidProgram;
            p.maximum = @min(p.population, std.math.cast(usize, try int(get(v, "maximum"))) orelse return error.InvalidProgram);
        }
    } else if (kind == .tuple) {
        const parts = get(v, "parts");
        if (parts != .array or parts.array.items.len > h.capacity) return error.Unsupported;
        const children = try a.alloc(h.Program, parts.array.items.len);
        for (parts.array.items, children) |raw, *leaf| {
            const tag = try str(get(raw, "kind"));
            if (eq(tag, "tuple") or eq(tag, "dependent")) return error.Unsupported;
            leaf.* = try parseProgram(a, raw);
        }
        p.parts = children;
    } else if (kind == .list) {
        p.minimum = std.math.cast(usize, try int(get(v, "minimum"))) orelse return error.InvalidProgram;
        p.maximum = std.math.cast(usize, try int(get(v, "maximum"))) orelse return error.InvalidProgram;
        if (eq(name, "sequence")) {
            const raw = get(v, "element");
            const tag = try str(get(raw, "kind"));
            if (eq(tag, "list") or eq(tag, "sequence") or eq(tag, "tuple")) return error.Unsupported;
            const elements = try a.alloc(h.Program, 1);
            elements[0] = try parseProgram(a, raw);
            p.parts = elements;
        } else {
            p.bounds = .{ .lo = try int(get(v, "lo")), .hi = try int(get(v, "hi")) };
        }
    } else if (kind == .constant) {
        p.offset = try int(get(v, "value"));
    } else if (kind == .sample) {
        const values = get(v, "values");
        if (values != .array or values.array.items.len == 0) return error.InvalidProgram;
        p.bounds.hi = @intCast(values.array.items.len - 1);
    } else if (!p.isBool()) p.bounds = .{ .lo = try int(get(v, "lo")), .hi = try int(get(v, "hi")) };
    if (kind == .affine) {
        p.scale = try int(get(v, "scale"));
        p.offset = try int(get(v, "offset"));
    }
    if (sum_readings and get(v, "shrink") == .bool) p.shrink_counted = flag(get(v, "shrink"));
    p.sized = flag(get(v, "sized"));
    p.even_only = flag(get(v, "even_only"));
    p.suppress_filter = flag(get(v, "suppress_filter"));
    if (get(v, "multiple_of") != .null) p.multiple_of = try int(get(v, "multiple_of"));
    if (get(v, "fail_at") != .null) p.fail_at = try int(get(v, "fail_at"));
    if (get(v, "fail_through") != .null) p.fail_through = try int(get(v, "fail_through"));
    try p.validateForReplay();
    return p;
}
// Avoid one full-width division per digit on every observation. Divide
// high-to-low 64-bit words by 10^19 and write the remainders backwards.
fn decimal(n: i1096, buf: *[331]u8) []const u8 {
    if (std.math.cast(i128, n)) |small| return std.fmt.bufPrint(buf, "{d}", .{small}) catch unreachable;
    var limbs: [(@bitSizeOf(@TypeOf(n)) + 63) / 64]u64 = undefined;
    var magnitude = @abs(n);
    var left: usize = 0;
    while (magnitude != 0) : (left += 1) {
        limbs[left] = @truncate(magnitude);
        magnitude >>= 64;
    }
    var pos: usize = buf.len;
    while (left > 0) {
        var rem: u64 = 0;
        var i = left;
        while (i > 0) {
            i -= 1;
            const combined = (@as(u128, rem) << 64) | limbs[i];
            limbs[i] = @intCast(combined / 10_000_000_000_000_000_000);
            rem = @intCast(combined % 10_000_000_000_000_000_000);
        }
        if (limbs[left - 1] == 0) left -= 1;
        for (0..19) |_| {
            pos -= 1;
            buf[pos] = '0' + @as(u8, @intCast(rem % 10));
            rem /= 10;
            if (left == 0 and rem == 0) break;
        }
    }
    if (n < 0) {
        pos -= 1;
        buf[pos] = '-';
    }
    return buf[pos..];
}

const Num = struct {
    n: i1096,
    pub fn jsonStringify(self: Num, js: anytype) !void {
        if (@abs(self.n) < 1 << 63) return js.write(@as(i64, @intCast(self.n)));
        var b: [331]u8 = undefined;
        try js.write(.{ "integer", decimal(self.n, &b) });
    }
};
fn num(x: i1096) Num {
    return .{ .n = x };
}
const Trace = struct {
    out: std.ArrayList(u8),
    p: h.Program,
    raw: J,
    count: usize = 0,
    fn draws(self: *Trace, e: h.Event) !void {
        const w = self.out.writer();
        if (self.p.kind == .filter) return std.json.stringify(.{num(e.draws[e.count - 1])}, .{}, w);
        if (self.p.kind == .dict) {
            const keys = get(self.raw, "values").array.items;
            try w.writeAll("[{");
            var i: usize = 0;
            while (i < e.count) : (i += 2) {
                if (i != 0) try w.writeByte(',');
                try std.json.stringify(keys[@intCast(e.draws[i])], .{}, w);
                try w.writeByte(':');
                try std.json.stringify(e.draws[i + 1] != 0, .{}, w);
            }
            return w.writeAll("}]");
        }
        if (self.p.kind == .flatmap) {
            try w.print("[[{d},[", .{e.draws[0]});
            for (1..e.count) |i| {
                if (i > 1) try w.writeByte(',');
                try std.json.stringify(e.draws[i] != 0, .{}, w);
            }
            return w.writeAll("]]]");
        }
        if (self.p.positional() or self.p.kind == .tuple or self.p.kind == .list) try w.writeByte('[');
        try w.writeByte('[');
        for (0..e.count) |i| {
            if (i != 0) try w.writeByte(',');
            const leaf = self.p.part(i);
            if (self.p.positional()) {
                try std.json.stringify(get(self.raw, "values").array.items[@intCast(e.draws[i])], .{}, w);
            } else if (leaf.isBool()) {
                try std.json.stringify(e.draws[i] != 0, .{}, w);
            } else if (leaf.kind == .sample) {
                const raw = switch (self.p.kind) {
                    .tuple => get(self.raw, "parts").array.items[i],
                    .list => get(self.raw, "element"),
                    else => self.raw,
                };
                try std.json.stringify(get(raw, "values").array.items[@intCast(e.values[i])], .{}, w);
            } else try std.json.stringify(num(e.draws[i]), .{}, w);
        }
        try w.writeByte(']');
        if (self.p.positional() or self.p.kind == .tuple or self.p.kind == .list) try w.writeByte(']');
    }
    fn observe(ctx: ?*anyopaque, e: h.Event) !void {
        const self: *Trace = @ptrCast(@alignCast(ctx.?));
        const w = self.out.writer();
        if (self.count != 0) try w.writeByte(',');
        self.count += 1;
        try w.print("{{\"phase\":\"{s}\",\"verdict\":\"{s}\",\"draws\":", .{ @tagName(e.phase), @tagName(e.verdict) });
        if (e.verdict == .interrupted and self.p.kind != .counted) try w.writeAll("[]") else try self.draws(e);
        if (e.phase == .shrink) try w.print(",\"accepted\":{}", .{e.accepted});
        try w.writeAll(",\"choice_nodes\":");
        if (e.phase == .unreported) return w.writeAll("null}");
        try w.writeByte('[');
        var first = true;
        for (0..e.count + @as(usize, @intFromBool(e.partial != .marker and e.continuation != null and !self.p.exhausted(e.count)))) |i| {
            if (if (i % self.p.width() == 0) e.continuation else null) |c| {
                if (!first) try w.writeByte(',');
                first = false;
                try std.json.stringify(.{ .type = "boolean", .value = i < e.count or e.partial == .element, .was_forced = c.forced(i / self.p.width()), .constraints = .{ .p = c.p } }, .{}, w);
                if (i == e.count) break;
            }
            const leaf = self.p.part(i);
            if (leaf.kind == .constant) continue;
            if (!first) try w.writeByte(',');
            first = false;
            if (leaf.isBool()) {
                try std.json.stringify(.{ .type = "boolean", .value = e.values[i] != 0, .was_forced = leaf.p == 0 or leaf.p == 1, .constraints = .{ .p = leaf.p } }, .{}, w);
            } else {
                try std.json.stringify(.{ .type = "integer", .value = num(e.values[i]), .was_forced = false, .constraints = .{ .min_value = num(e.bounds[i].lo), .max_value = num(e.bounds[i].hi), .weights = null, .shrink_towards = 0 } }, .{}, w);
            }
        }
        try w.writeAll("]}");
    }
};
fn alwaysFail(_: []const i128) h.Verdict {
    return .fail;
}
const comp = h.composite;
fn useComposite(v: J) bool {
    const kind = str(get(v, "kind")) catch return false;
    if (eq(kind, "ipv4") or eq(kind, "ipv6") or eq(kind, "uuid")) return true;
    if (eq(kind, "tree") or eq(kind, "branch") or eq(kind, "unique") or eq(kind, "set")) return true;
    if (eq(kind, "sequence")) {
        const element = get(get(v, "element"), "kind");
        if (element != .string) return false;
        return eq(element.string, "branch") or eq(element.string, "tuple") or eq(element.string, "sequence") or eq(element.string, "constant");
    }
    if (eq(kind, "tuple")) {
        const parts = get(v, "parts");
        if (parts == .array) for (parts.array.items) |part| {
            const tag = get(part, "kind");
            if (tag == .string and (eq(tag.string, "sequence") or eq(tag.string, "tuple") or eq(tag.string, "branch"))) return true;
        };
    }
    return false;
}

fn recipe(a: Allocator, v: J, depth: usize) anyerror!comp.Recipe {
    if (depth > 32) return error.Unsupported;
    const kind = std.meta.stringToEnum(comp.Kind, try str(get(v, "kind"))) orelse return error.Unsupported;
    var p = comp.Recipe{ .kind = kind };
    switch (kind) {
        .ipv4 => if (get(v, "base") != .null) {
            p.subnet = .{ .base = std.math.cast(u32, try int(get(v, "base"))) orelse return error.InvalidProgram, .prefix = std.math.cast(u6, try int(get(v, "prefix"))) orelse return error.InvalidProgram };
        },
        .ipv6 => p.mixed = flag(get(v, "mixed")),
        .uuid => {
            p.allow_nil = flag(get(v, "allow_nil"));
            p.version = std.math.cast(u8, try int(get(v, "version"))) orelse return error.InvalidProgram;
        },
        .tree => {
            p.max_depth = std.math.cast(usize, try int(get(v, "depth"))) orelse return error.InvalidProgram;
            p.max_leaves = std.math.cast(usize, try int(get(v, "leaves"))) orelse return error.InvalidProgram;
            const leaf = try a.alloc(comp.Recipe, 1);
            leaf[0] = .{ .kind = .integer, .bounds = .{ .lo = try int(get(v, "lo")), .hi = try int(get(v, "hi")) } };
            p.parts = leaf;
        },
        .tuple, .branch => {
            const parts = get(v, "parts");
            if (parts != .array) return error.InvalidProgram;
            const children = try a.alloc(comp.Recipe, parts.array.items.len);
            for (parts.array.items, children) |part, *child| child.* = try recipe(a, part, depth + 1);
            p.parts = children;
        },
        .sequence, .unique, .set => {
            p.minimum = std.math.cast(usize, try int(get(v, "minimum"))) orelse return error.InvalidProgram;
            p.maximum = std.math.cast(usize, try int(get(v, "maximum"))) orelse return error.InvalidProgram;
            if (kind == .sequence) {
                const parts = try a.alloc(comp.Recipe, 1);
                parts[0] = try recipe(a, get(v, "element"), depth + 1);
                p.parts = parts;
            } else p.bounds = .{ .lo = try int(get(v, "lo")), .hi = try int(get(v, "hi")) };
        },
        .sample => {
            const values = get(v, "values");
            if (values != .array) return error.InvalidProgram;
            const items = try a.alloc(comp.Value, values.array.items.len);
            for (values.array.items, items) |raw, *item| item.* = switch (raw) {
                .string => .{ .string = raw.string },
                .bool => .{ .boolean = raw.bool },
                else => .{ .integer = try int(raw) },
            };
            p.values = items;
        },
        .weighted => p.probability = try number(get(v, "p")),
        .integer, .affine, .boolean, .constant => {
            const leaf = try parseProgram(a, v);
            p.bounds = leaf.bounds;
            p.offset = leaf.offset;
            p.scale = leaf.scale;
        },
    }
    return p;
}

const CompositeTrace = struct {
    count: usize = 0,
    out: std.ArrayList(u8),
    fn value(self: *CompositeTrace, v: comp.Value) anyerror!void {
        const w = self.out.writer();
        switch (v) {
            .ipv4 => |x| try w.print("\"{d}.{d}.{d}.{d}\"", .{ x >> 24, x >> 16 & 255, x >> 8 & 255, x & 255 }),
            .ipv6, .uuid => |x| try w.print("\"{x:0>32}\"", .{x}),
            .integer => |x| try std.json.stringify(num(x), .{}, w),
            .string => |s| try std.json.stringify(s, .{}, w),
            .boolean => |b| try std.json.stringify(b, .{}, w),
            .array, .set => |fields| {
                if (v == .set) try w.writeAll("[\"set\",");
                try w.writeByte('[');
                for (fields, 0..) |field, i| {
                    if (i != 0) try w.writeByte(',');
                    try self.value(field);
                }
                try w.writeByte(']');
                if (v == .set) try w.writeByte(']');
            },
        }
    }
    fn observe(ctx: ?*anyopaque, event: comp.Event) anyerror!void {
        const self: *CompositeTrace = @ptrCast(@alignCast(ctx.?));
        const w = self.out.writer();
        if (self.count != 0) try w.writeByte(',');
        self.count += 1;
        try w.print("{{\"phase\":\"{s}\",\"verdict\":\"{s}\",\"draws\":[", .{ @tagName(event.phase), @tagName(event.verdict) });
        if (event.value) |v| try self.value(v);
        try w.writeAll("],\"choice_nodes\":[");
        for (event.nodes, 0..) |n, i| {
            if (i != 0) try w.writeByte(',');
            switch (n.value) {
                .boolean => |b| try std.json.stringify(.{ .type = "boolean", .value = b, .was_forced = n.forced, .constraints = .{ .p = n.probability } }, .{}, w),
                .integer => |x| try std.json.stringify(.{ .type = "integer", .value = num(x), .was_forced = false, .constraints = .{ .min_value = num(n.bounds.lo), .max_value = num(n.bounds.hi), .weights = null, .shrink_towards = 0 } }, .{}, w),
            }
        }
        try w.writeAll("]}");
    }
    fn fail(_: ?*anyopaque, _: comp.Value) h.Verdict {
        return .fail;
    }
};

fn executeComposite(a: Allocator, req: J, default_budget: usize) ![]const u8 {
    const raw = get(req, "program");
    if (get(raw, "fail_at") != .null) return error.Unsupported;
    const p = try recipe(a, raw, 0);
    var trace = CompositeTrace{ .out = std.ArrayList(u8).init(a) };
    const w = trace.out.writer();
    var settings = comp.Settings{ .budget = default_budget, .observe = CompositeTrace.observe, .context = &trace, .suppress_filter = flag(get(raw, "suppress_filter")) };
    if (get(req, "op") != .null and !eq(try str(get(req, "op")), "run")) {
        if (!eq(try str(get(req, "op")), "replay")) return error.Unsupported;
        settings.property = CompositeTrace.fail;
        try w.writeAll("{\"event\":");
        const e = try comp.replay(a, p, settings, try str(get(req, "blob")));
        if (e.verdict != .fail) return error.InvalidReplay;
        var buf: tape.Buffer = undefined;
        try w.print(",\"blob\":\"{s}\"}}", .{try e.encode(&buf)});
    } else {
        settings.seed = std.math.cast(u64, try int(get(req, "seed"))) orelse return error.InvalidSeed;
        if (get(req, "budget") != .null) settings.budget = std.math.cast(usize, try int(get(req, "budget"))) orelse return error.InvalidBudget;
        if (settings.budget > 100000) return error.Unsupported;
        try w.writeAll("{\"trace\":[");
        const result = try comp.check(a, p, settings);
        try w.print("],\"result\":{{\"status\":\"{s}\"", .{@tagName(result)});
        if (result == .health_check) try w.writeAll(",\"check\":\"filter_too_much\"");
        try w.writeAll("}}");
    }
    return trace.out.items;
}

const FloatWire = struct {
    x: f64,
    pub fn jsonStringify(self: FloatWire, js: anytype) !void {
        const raw: u64 = @bitCast(self.x);
        if (std.math.isFinite(self.x) and raw != 1 << 63) return js.write(self.x);
        try js.write(.{ "float", num(raw) });
    }
};
fn floatDomain(p: J) !h.floats.Domain {
    const width = std.math.cast(usize, try int(get(p, "width"))) orelse return error.InvalidWidth;
    const lo = if (get(p, "lo") == .null) -std.math.inf(f64) else try number(get(p, "lo"));
    const hi = if (get(p, "hi") == .null) std.math.inf(f64) else try number(get(p, "hi"));
    const low = if (flag(get(p, "lo_open"))) try inside(width, lo, std.math.inf(f64)) else lo;
    const high = if (flag(get(p, "hi_open"))) try inside(width, hi, -std.math.inf(f64)) else hi;
    return h.floats.Domain.init(width, low, high);
}

fn inside(width: usize, x: f64, direction: f64) !f64 {
    if (!std.math.isFinite(x)) return error.InvalidBounds;
    if (width == 32) return std.math.nextAfter(f32, @floatCast(x), @floatCast(direction));
    return std.math.nextAfter(f64, x, direction);
}

fn floatRun(a: Allocator, req: J, default_budget: usize) ![]const u8 {
    const p = get(req, "program");
    const op = if (get(req, "op") == .null) "run" else try str(get(req, "op"));
    const replay = eq(op, "replay");
    if (!replay and !eq(op, "run")) return error.Unsupported;
    const d = try floatDomain(p);
    const seed = if (replay) 0 else std.math.cast(u64, try int(get(req, "seed"))) orelse return error.InvalidSeed;
    const budget = if (replay) 1 else if (get(req, "budget") == .null) default_budget else std.math.cast(usize, try int(get(req, "budget"))) orelse return error.InvalidBudget;
    if (budget > 100000) return error.InvalidBudget;
    var g = try h.floats.Generator.init(seed, budget, d);
    var out = std.ArrayList(u8).init(a);
    const w = out.writer();
    const constraints = .{ .min_value = FloatWire{ .x = d.low }, .max_value = FloatWire{ .x = d.high }, .smallest_nonzero_magnitude = d.minimum, .allow_nan = d.allowNan(), .allow_infinity = d.allowInfinity() };
    const phase: []const u8 = if (replay) "final" else "generate";
    const verdict: []const u8 = if (replay) "fail" else "pass";
    try w.writeAll(if (replay) "{\"event\":" else "{\"trace\":[");
    var first = true;
    while (true) {
        const draw = if (replay) try d.replay(try str(get(req, "blob"))) else g.next() orelse break;
        if (!first) try w.writeByte(',');
        first = false;
        var buf: [16]u8 = undefined;
        const hex = try std.fmt.bufPrint(&buf, "{x:0>16}", .{@as(u64, @bitCast(draw.value))});
        const node = .{ .type = "float", .value = FloatWire{ .x = draw.raw }, .was_forced = false, .constraints = constraints };
        try std.json.stringify(.{ .phase = phase, .verdict = verdict, .draws = .{.{ "f64", hex }}, .choice_nodes = .{node} }, .{}, w);
        if (replay) {
            var encoded: [40]u8 = undefined;
            try w.print(",\"blob\":\"{s}\"}}", .{draw.encode(&encoded)});
            return out.items;
        }
    }
    try w.writeAll("],\"result\":{\"status\":\"pass\"}}");
    return out.items;
}

fn sizedRun(a: Allocator, req: J, default_budget: usize) ![]const u8 {
    const p = get(req, "program");
    const op = if (get(req, "op") == .null) "run" else try str(get(req, "op"));
    const replay = eq(op, "replay");
    if (!replay and !eq(op, "run")) return error.Unsupported;
    const kind = try str(get(p, "kind"));
    const gen_kind: h.sized.Kind = if (eq(kind, "binary")) .binary else if (eq(kind, "text"))
        .{ .text = if (get(p, "alphabet") == .null) null else try str(get(p, "alphabet")) }
    else blk: {
        const codec = try str(get(p, "codec"));
        break :blk .{ .characters = .{
            .limit = if (eq(codec, "ascii")) 127 else if (eq(codec, "latin-1") or eq(codec, "iso-8859-1")) 255 else if (eq(codec, "utf-8")) 0x10ffff else return error.Unsupported,
            .low = std.math.cast(u32, try int(get(p, "min_codepoint"))) orelse return error.InvalidBounds,
            .high = std.math.cast(u32, try int(get(p, "max_codepoint"))) orelse return error.InvalidBounds,
            .include = try str(get(p, "include_characters")),
            .exclude = try str(get(p, "exclude_characters")),
        } };
    };
    const low = if (gen_kind == .characters) 1 else std.math.cast(usize, try int(get(p, "minimum"))) orelse return error.InvalidBounds;
    const high = if (gen_kind == .characters) 1 else std.math.cast(usize, try int(get(p, "maximum"))) orelse return error.InvalidBounds;
    const seed = if (replay) 0 else std.math.cast(u64, try int(get(req, "seed"))) orelse return error.InvalidSeed;
    const budget = if (replay) 1 else if (get(req, "budget") == .null) default_budget else std.math.cast(usize, try int(get(req, "budget"))) orelse return error.InvalidBudget;
    if (budget > 100000) return error.InvalidBudget;
    var g = try h.sized.Generator.init(a, seed, budget, gen_kind, low, high);
    var out = std.ArrayList(u8).init(a);
    const w = out.writer();
    const record = if (replay) try g.replay(try str(get(req, "blob"))) else null;
    const phase: []const u8 = if (replay) "final" else "generate";
    const verdict: []const u8 = if (replay) "fail" else "pass";
    try w.writeAll(if (replay) "{\"event\":" else "{\"trace\":[");
    var first = true;
    while (true) {
        const value = if (record) |r| r.value else try g.next() orelse break;
        if (!first) try w.writeByte(',');
        first = false;
        if (g.binary) {
            const enc = std.base64.standard.Encoder;
            const b = enc.encode(try a.alloc(u8, enc.calcSize(value.len)), value);
            const draw = .{ "bytes", b };
            const node = .{ .type = "bytes", .value = draw, .was_forced = false, .constraints = .{ .min_size = low, .max_size = high } };
            try std.json.stringify(.{ .phase = phase, .verdict = verdict, .draws = .{draw}, .choice_nodes = .{node} }, .{}, w);
        } else {
            const node = .{ .type = "string", .value = value, .was_forced = false, .constraints = .{ .min_size = low, .max_size = high, .intervals = g.ranges() } };
            const nodes = [_]@TypeOf(node){node};
            try std.json.stringify(.{ .phase = phase, .verdict = verdict, .draws = .{value}, .choice_nodes = nodes[0..@intFromBool(g.ranges().len != 0)] }, .{}, w);
        }
        if (record) |r| {
            try w.print(",\"blob\":\"{s}\"}}", .{r.blob});
            return out.items;
        }
    }
    try w.writeAll("],\"result\":{\"status\":\"pass\"}}");
    return out.items;
}

const Big = h.arbitrary.Big;
fn bigInt(a: Allocator, v: J) !Big {
    if (v == .integer) return Big.initSet(a, v.integer);
    if (v != .array or v.array.items.len != 2 or !eq(try str(v.array.items[0]), "integer")) return error.InvalidInteger;
    const text = try str(v.array.items[1]);
    var n = try Big.init(a);
    try n.setString(10, text);
    if (n.bitCountAbs() < 64 or !eq(try n.toString(a, 10, .lower), text)) return error.InvalidInteger;
    return n;
}
const BigWire = struct {
    value: Big,
    pub fn jsonStringify(self: BigWire, js: anytype) !void {
        const n = self.value;
        if (n.bitCountAbs() < 64) return js.write(n.toInt(i64) catch unreachable);
        try js.write(.{ "integer", n.toString(n.allocator, 10, .lower) catch |err| switch (err) {
            error.InvalidBase => unreachable,
            error.OutOfMemory => return error.OutOfMemory,
        } });
    }
};

fn bigReplay(a: Allocator, req: J) ![]const u8 {
    const p = get(req, "program");
    const bounds = h.arbitrary.Range{ .lo = try bigInt(a, get(p, "lo")), .hi = try bigInt(a, get(p, "hi")) };
    const start = try bigInt(a, get(p, "fail_at"));
    const end = if (get(p, "fail_through") == .null) null else try bigInt(a, get(p, "fail_through"));
    const record = try h.arbitrary.replay(a, bounds, try str(get(req, "blob")));
    const verdict: []const u8 = if (record.fails(start, end)) "fail" else "pass";
    const x = BigWire{ .value = record.value };
    const node = .{ .type = "integer", .value = x, .was_forced = false, .constraints = .{ .min_value = BigWire{ .value = bounds.lo }, .max_value = BigWire{ .value = bounds.hi }, .weights = null, .shrink_towards = 0 } };
    const event = .{ .phase = "final", .verdict = verdict, .draws = .{x}, .choice_nodes = .{node} };
    return std.json.stringifyAlloc(a, .{ .blob = record.blob, .event = event }, .{});
}
fn bigRun(a: Allocator, req: J, default_budget: usize, dependent: bool) ![]const u8 {
    const raw = get(req, "program");
    const seed = std.math.cast(u64, try int(get(req, "seed"))) orelse return error.InvalidSeed;
    const budget = if (get(req, "budget") == .null) default_budget else std.math.cast(usize, try int(get(req, "budget"))) orelse return error.InvalidBudget;
    if (budget > 100000) return error.InvalidBudget;
    const bounds = h.arbitrary.Range{ .lo = try bigInt(a, get(raw, "lo")), .hi = try bigInt(a, get(raw, "hi")) };
    var g = try h.arbitrary.Generator.init(a, seed, budget, bounds, dependent);
    var out = std.ArrayList(u8).init(a);
    const w = out.writer();
    try w.writeAll("{\"trace\":[");
    while (try g.next()) |row| {
        if (g.count > 1) try w.writeByte(',');
        const draws = [_]BigWire{ .{ .value = row[0] }, .{ .value = row[1] }, .{ .value = row[2] } };
        const slice = draws[0..if (dependent) @as(usize, 3) else 1];
        try w.writeAll("{\"phase\":\"generate\",\"verdict\":\"pass\",\"draws\":");
        try std.json.stringify(slice, .{}, w);
        try w.writeAll(",\"choice_nodes\":[");
        for (slice, 0..) |value, i| {
            if (i > 0) try w.writeByte(',');
            const r = if (i == 2) h.arbitrary.Range.between(row[0], row[1]) else bounds;
            try std.json.stringify(.{ .type = "integer", .value = value, .was_forced = false, .constraints = .{ .min_value = BigWire{ .value = r.lo }, .max_value = BigWire{ .value = r.hi }, .weights = null, .shrink_towards = 0 } }, .{}, w);
        }
        try w.writeAll("]}");
    }
    try w.writeAll("],\"result\":{\"status\":\"pass\"}}");
    return out.items;
}
fn execute(a: Allocator, req: J, default_budget: usize) ![]const u8 {
    const raw = get(req, "program");
    const kind = try str(get(raw, "kind"));
    if (eq(kind, "tuple") and get(raw, "parts") == .array and primitiveTuple(get(raw, "parts").array.items, get(req, "op") != .null)) return tupleRun(a, req, get(raw, "parts").array.items, default_budget);
    if (eq(kind, "streams")) return branchRun(a, req, default_budget);
    if (eq(kind, "float")) return floatRun(a, req, default_budget);
    if (eq(kind, "binary") or eq(kind, "text") or eq(kind, "characters")) return sizedRun(a, req, default_budget);
    if (eq(kind, "integer") and get(req, "op") != .null and eq(try str(get(req, "op")), "replay") and get(raw, "multiple_of") == .null and !flag(get(raw, "even_only"))) return bigReplay(a, req);
    const dependent = eq(kind, "dependent");
    if ((dependent or eq(kind, "integer")) and (get(req, "op") == .null or eq(try str(get(req, "op")), "run")) and
        get(raw, "fail_at") == .null and get(raw, "fail_through") == .null and get(raw, "multiple_of") == .null and !flag(get(raw, "even_only")))
    {
        inline for (.{ "lo", "hi" }) |key| {
            const v = get(raw, key);
            if (v == .array) {
                if (dependent) {
                    _ = parseInteger(i128, v) catch return bigRun(a, req, default_budget, true);
                } else {
                    _ = parseInteger(i1096, v) catch return bigRun(a, req, default_budget, false);
                }
            }
        }
    }
    if (eq(kind, "integer")) {
        inline for (.{ "lo", "hi", "fail_at", "fail_through", "multiple_of" }) |key| {
            const value = get(raw, key);
            if (value == .array and std.math.cast(i128, try parseInteger(i1096, value)) == null)
                return executeWide(a, req, default_budget);
        }
    }
    if (useComposite(get(req, "program"))) return executeComposite(a, req, default_budget);
    const p = try parseProgram(a, get(req, "program"));
    var trace = Trace{ .out = std.ArrayList(u8).init(a), .p = p, .raw = get(req, "program") };
    const w = trace.out.writer();
    var settings = h.Settings{ .seed = 0, .budget = default_budget, .observe = Trace.observe, .context = &trace };
    if (get(req, "op") != .null and !eq(try str(get(req, "op")), "run")) {
        if (!eq(try str(get(req, "op")), "replay")) return error.Unsupported;
        const blob = try str(get(req, "blob"));
        try w.writeAll("{\"event\":");
        const threshold = eq(try str(get(trace.raw, "kind")), "list") or p.kind == .counted or p.kind == .integer or p.kind == .affine;
        if (threshold and p.fail_at == null) return error.DidNotReproduce;
        if (p.fail_at == null) settings.property = alwaysFail;
        const event = try h.replayEvent(p, settings, blob);
        if (p.kind == .counted and event.verdict != .fail and event.verdict != .pass) return error.DidNotReproduce;
        var buf: tape.Buffer = undefined;
        try w.print(",\"blob\":\"{s}\"}}", .{h.encodeEvent(p, event, &buf)});
        return trace.out.items;
    }
    if (p.sum_readings and get(raw, "shrink") != .bool) return error.Unsupported;
    settings.seed = std.math.cast(u64, try int(get(req, "seed"))) orelse return error.InvalidSeed;
    if (get(req, "budget") != .null) settings.budget = std.math.cast(usize, try int(get(req, "budget"))) orelse return error.InvalidBudget;
    if (settings.budget > 100000) return error.Unsupported;
    try w.writeAll("{\"trace\":[");
    const result = try h.check(a, p, settings);
    try w.print("],\"result\":{{\"status\":\"{s}\"", .{@tagName(result.status)});
    if (result.status == .health_check) try w.writeAll(",\"check\":\"filter_too_much\"");
    if (result.final) |e| {
        var buf: tape.Buffer = undefined;
        try w.print(",\"blob\":\"{s}\",\"draws\":", .{h.encodeEvent(p, e, &buf)});
        try trace.draws(e);
    }
    try w.writeAll("}}");
    return trace.out.items;
}
fn process(a: Allocator, line: []const u8) ![]const u8 {
    return execute(a, try std.json.parseFromSliceLeaky(J, a, line, .{}), 32);
}
pub fn main() !void {
    var args = std.process.args();
    _ = args.next();
    if (args.next()) |path| return verify(path);
    var input = std.io.bufferedReader(std.io.getStdIn().reader());
    const stdout = std.io.getStdOut().writer();
    while (true) {
        var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
        defer arena.deinit();
        const a = arena.allocator();
        const line = try input.reader().readUntilDelimiterOrEofAlloc(a, '\n', 1024 * 1024) orelse return;
        const out = process(a, line) catch |e| {
            try stdout.print("{{\"error\":\"{s}\"}}\n", .{if (e == error.Unsupported) "unsupported" else @errorName(e)});
            continue;
        };
        try stdout.writeAll(out);
        try stdout.writeByte('\n');
    }
}

fn equal(x: J, y: J) bool {
    if (std.meta.activeTag(x) != std.meta.activeTag(y)) return false;
    switch (x) {
        .null => return true,
        .bool => return x.bool == y.bool,
        .string => return eq(x.string, y.string),
        .number_string => return eq(x.number_string, y.number_string),
        .integer => return x.integer == y.integer,
        .float => return @as(u64, @bitCast(x.float)) == @as(u64, @bitCast(y.float)),
        .array => {
            if (x.array.items.len != y.array.items.len) return false;
            for (x.array.items, y.array.items) |a, b| if (!equal(a, b)) return false;
        },
        .object => {
            if (x.object.count() != y.object.count()) return false;
            var it = x.object.iterator();
            while (it.next()) |kv| if (!equal(kv.value_ptr.*, y.object.get(kv.key_ptr.*) orelse return false)) return false;
        },
    }
    return true;
}

fn verify(path: []const u8) !void {
    const alloc = std.heap.page_allocator;
    var dir = try std.fs.cwd().openDir(path, .{ .iterate = true });
    defer dir.close();
    var walk = try dir.walk(alloc);
    defer walk.deinit();
    var runs: usize = 0;
    var calls: usize = 0;
    var replays: usize = 0;
    var skips: usize = 0;
    while (try walk.next()) |file| {
        if (file.kind != .file or !std.mem.endsWith(u8, file.basename, ".json")) continue;
        var arena = std.heap.ArenaAllocator.init(alloc);
        defer arena.deinit();
        const a = arena.allocator();
        const raw = try file.dir.readFileAlloc(a, file.basename, 100 * 1024 * 1024);
        const doc = try std.json.parseFromSliceLeaky(J, a, raw, .{});
        const budget: usize = @intCast(try int(get(get(doc, "settings"), "test_cases")));
        for (get(doc, "runs").array.items, 0..) |req, i| {
            var scratch = std.heap.ArenaAllocator.init(alloc);
            defer scratch.deinit();
            const s = scratch.allocator();
            const body = execute(s, req, budget) catch |e| switch (e) {
                error.Unsupported => {
                    skips += 1;
                    continue;
                },
                else => return e,
            };
            const out = try std.json.parseFromSliceLeaky(J, s, body, .{});
            const trace = get(req, "trace");
            if (!equal(trace, get(out, "trace")) or !equal(get(req, "result"), get(out, "result"))) {
                std.debug.print("{s} row {d} differs\n", .{ file.path, i });
                return error.Mismatch;
            }
            const blob = get(get(req, "result"), "blob");
            if (blob != .null) {
                var replay = J{ .object = std.json.ObjectMap.init(s) };
                try replay.object.put("program", get(req, "program"));
                try replay.object.put("op", .{ .string = "replay" });
                try replay.object.put("blob", blob);
                const response = try std.json.parseFromSliceLeaky(J, s, try execute(s, replay, budget), .{});
                if (!equal(get(response, "event"), trace.array.items[trace.array.items.len - 1]) or !equal(get(response, "blob"), blob)) return error.ReplayMismatch;
                replays += 1;
            }
            runs += 1;
            calls += trace.array.items.len;
        }
    }
    if (runs == 0) return error.EmptyCorpus;
    try std.io.getStdOut().writer().print("{d} runs, {d} callbacks, {d} replays, {d} skipped\n", .{ runs, calls, replays, skips });
}

const WideTrace = struct {
    out: std.ArrayList(u8),
    settings: h.wide.Settings,
    count: usize = 0,
    multiple: i1096,
    even: bool,
    threshold: ?i1096,
    upper: ?i1096,

    fn property(ctx: ?*anyopaque, x: i1096) h.Verdict {
        const t: *WideTrace = @ptrCast(@alignCast(ctx.?));
        if ((t.even and @rem(x, 2) != 0) or (t.multiple != 1 and @rem(x, t.multiple) != 0)) return .reject;
        if (t.threshold) |lo| if (x >= lo and x <= (t.upper orelse x)) return .fail;
        return .pass;
    }
    fn observe(ctx: ?*anyopaque, e: h.wide.Event) !void {
        const t: *WideTrace = @ptrCast(@alignCast(ctx.?));
        const w = t.out.writer();
        if (t.count != 0) try w.writeByte(',');
        t.count += 1;
        try w.print("{{\"phase\":\"{s}\",\"verdict\":\"{s}\",\"draws\":", .{ @tagName(e.phase), @tagName(e.verdict) });
        try std.json.stringify(.{num(e.value)}, .{}, w);
        if (e.phase == .shrink) try w.print(",\"accepted\":{}", .{e.accepted});
        if (e.phase == .unreported) return w.writeAll(",\"choice_nodes\":null}");
        try w.writeAll(",\"choice_nodes\":[");
        try std.json.stringify(.{ .type = "integer", .value = num(e.value), .was_forced = false, .constraints = .{ .min_value = num(t.settings.lo), .max_value = num(t.settings.hi), .weights = null, .shrink_towards = 0 } }, .{}, w);
        try w.writeAll("]}");
    }
};
fn optionalWide(v: J) !?i1096 {
    return if (v == .null) null else try parseInteger(i1096, v);
}
fn executeWide(a: Allocator, req: J, default_budget: usize) ![]const u8 {
    const v = get(req, "program");
    var trace = WideTrace{
        .out = std.ArrayList(u8).init(a),
        .settings = .{
            .lo = try parseInteger(i1096, get(v, "lo")),
            .hi = try parseInteger(i1096, get(v, "hi")),
            .property = WideTrace.property,
            .observe = WideTrace.observe,
            .suppress_filter = flag(get(v, "suppress_filter")),
            .budget = default_budget,
        },
        .multiple = try optionalWide(get(v, "multiple_of")) orelse 1,
        .even = flag(get(v, "even_only")),
        .threshold = try optionalWide(get(v, "fail_at")),
        .upper = try optionalWide(get(v, "fail_through")),
    };
    if (trace.multiple <= 0) return error.InvalidProgram;
    const settings = &trace.settings;
    settings.context = &trace;
    const w = trace.out.writer();
    var buf: tape.WideBuffer = undefined;
    if (get(req, "op") != .null and !eq(try str(get(req, "op")), "run")) {
        if (!eq(try str(get(req, "op")), "replay")) return error.Unsupported;
        if (trace.threshold == null) return error.DidNotReproduce;
        try w.writeAll("{\"event\":");
        const e = try h.wide.replay(settings.*, try str(get(req, "blob")));
        try w.print(",\"blob\":\"{s}\"}}", .{tape.encodeWide(e.value, &buf)});
        return trace.out.items;
    }
    settings.seed = std.math.cast(u64, try int(get(req, "seed"))) orelse return error.InvalidSeed;
    if (get(req, "budget") != .null) settings.budget = std.math.cast(usize, try int(get(req, "budget"))) orelse return error.InvalidBudget;
    if (settings.budget > 100000) return error.Unsupported;
    try w.writeAll("{\"trace\":[");
    const result = try h.wide.check(a, settings.*);
    try w.print("],\"result\":{{\"status\":\"{s}\"", .{@tagName(result.status)});
    if (result.status == .health_check) try w.writeAll(",\"check\":\"filter_too_much\"");
    if (result.final) |x| {
        try w.print(",\"blob\":\"{s}\",\"draws\":", .{tape.encodeWide(x, &buf)});
        try std.json.stringify(.{num(x)}, .{}, w);
    }
    try w.writeAll("}}");
    return trace.out.items;
}

fn primitiveTuple(parts: []const J, replay: bool) bool {
    var mixed = replay;
    for (parts) |part| {
        const tag = str(get(part, "kind")) catch return false;
        if (eq(tag, "float") or eq(tag, "text") or eq(tag, "binary")) mixed = true else if (!eq(tag, "integer") and !eq(tag, "boolean")) return false;
    }
    return mixed;
}

fn tupleRun(a: Allocator, req: J, parts: []const J, default_budget: usize) ![]const u8 {
    const Stream = @import("stream.zig");
    const op = if (get(req, "op") == .null) "run" else try str(get(req, "op"));
    const replay = eq(op, "replay");
    if (!replay and !eq(op, "run")) return error.Unsupported;
    const seed = if (replay) 0 else std.math.cast(u64, try int(get(req, "seed"))) orelse return error.InvalidSeed;
    const budget = if (replay) 1 else if (get(req, "budget") == .null) default_budget else std.math.cast(usize, try int(get(req, "budget"))) orelse return error.InvalidBudget;
    if (budget == 0 or budget > 100000 or parts.len > tape.capacity) return error.InvalidBudget;
    const fields = if (replay) try tape.Fields.readPrefix(a, try str(get(req, "blob")), parts.len) else null;
    var root = Stream.root(seed);
    var out = std.ArrayList(u8).init(a);
    const w = out.writer();
    try w.writeAll(if (replay) "{\"event\":" else "{\"trace\":[");
    for (0..budget) |i| {
        if (i != 0) try w.writeByte(',');
        try w.writeAll(if (replay) "{\"phase\":\"final\",\"verdict\":\"fail\",\"draws\":[[" else "{\"phase\":\"generate\",\"verdict\":\"pass\",\"draws\":[[");
        var nodes = std.ArrayList(u8).init(a);
        const nw = nodes.writer();
        const minimal = i == 0 and budget > 1;
        var child = if (minimal) undefined else root.child();
        const rng: ?*Stream = if (minimal) null else &child;
        for (parts, 0..) |p, j| {
            if (j != 0) {
                try w.writeByte(',');
                try nw.writeByte(',');
            }
            const record = if (fields) |f| f.items[j] else null;
            const tag = try str(get(p, "kind"));
            if (eq(tag, "integer")) {
                const low = try parseInteger(i1096, get(p, "lo"));
                const high = try parseInteger(i1096, get(p, "hi"));
                if (low > high) return error.InvalidBounds;
                const x = if (record) |b| try tape.decodeWide(b) else if (rng) |r| r.wideInteger(low, high) else std.math.clamp(@as(i1096, 0), low, high);
                if (x < low or x > high) return error.InvalidReplay;
                try std.json.stringify(num(x), .{}, w);
                try std.json.stringify(.{ .type = "integer", .value = num(x), .was_forced = false, .constraints = .{ .min_value = num(low), .max_value = num(high), .weights = null, .shrink_towards = 0 } }, .{}, nw);
            } else if (eq(tag, "boolean")) {
                const x = if (record) |b| blk: {
                    const t = try tape.read(b);
                    if (t.items[0] != .boolean) return error.InvalidReplay;
                    break :blk t.items[0].boolean;
                } else if (rng) |r| r.boolean(0.5) else false;
                try std.json.stringify(x, .{}, w);
                try std.json.stringify(.{ .type = "boolean", .value = x, .was_forced = false, .constraints = .{ .p = @as(f64, 0.5) } }, .{}, nw);
            } else if (eq(tag, "float")) {
                const d = try floatDomain(p);
                const draw = if (record) |b| try d.replay(b) else d.draw(rng);
                try w.print("[\"f64\",\"{x:0>16}\"]", .{@as(u64, @bitCast(draw.value))});
                try std.json.stringify(.{ .type = "float", .value = FloatWire{ .x = draw.raw }, .was_forced = false, .constraints = .{ .min_value = FloatWire{ .x = d.low }, .max_value = FloatWire{ .x = d.high }, .smallest_nonzero_magnitude = d.minimum, .allow_nan = d.allowNan(), .allow_infinity = d.allowInfinity() } }, .{}, nw);
            } else {
                const k: h.sized.Kind = if (eq(tag, "binary")) .binary else .{ .text = if (get(p, "alphabet") == .null) null else try str(get(p, "alphabet")) };
                const low = std.math.cast(usize, try int(get(p, "minimum"))) orelse return error.InvalidBounds;
                const high = std.math.cast(usize, try int(get(p, "maximum"))) orelse return error.InvalidBounds;
                const g = try h.sized.Generator.init(a, seed, budget, k, low, high);
                if (!g.binary and g.ranges().len == 0) return error.Unsupported;
                const x = if (record) |b| (try g.replay(b)).value else try g.draw(rng);
                if (g.binary) {
                    const enc = std.base64.standard.Encoder;
                    const draw = .{ "bytes", enc.encode(try a.alloc(u8, enc.calcSize(x.len)), x) };
                    try std.json.stringify(draw, .{}, w);
                    try std.json.stringify(.{ .type = "bytes", .value = draw, .was_forced = false, .constraints = .{ .min_size = low, .max_size = high } }, .{}, nw);
                } else {
                    try std.json.stringify(x, .{}, w);
                    try std.json.stringify(.{ .type = "string", .value = x, .was_forced = false, .constraints = .{ .min_size = low, .max_size = high, .intervals = g.ranges() } }, .{}, nw);
                }
            }
        }
        try w.writeAll("]],\"choice_nodes\":[");
        try w.writeAll(nodes.items);
        try w.writeAll("]}");
    }
    if (fields) |f| try w.print(",\"blob\":\"{s}\"}}", .{f.prefix}) else try w.writeAll("],\"result\":{\"status\":\"pass\"}}");
    return out.items;
}

const branch = h.branches;
const BranchTrace = struct {
    out: std.ArrayList(u8),
    plan: *const branch.Plan,
    count: usize = 0,
    start: ?i1096,
    end: ?i1096,
    final: [branch.capacity]i1096 = undefined,

    fn predicate(ctx: ?*anyopaque, xs: []const i1096) h.Verdict {
        const t: *BranchTrace = @ptrCast(@alignCast(ctx.?));
        const start = t.start orelse return .pass;
        var sum: i1112 = 0;
        for (xs) |x| sum += x;
        return if (sum >= start and (t.end == null or sum <= t.end.?)) .fail else .pass;
    }
    fn draws(t: *BranchTrace, xs: []const i1096) !void {
        const w = t.out.writer();
        try w.writeByte('[');
        for (xs, 0..) |x, i| {
            if (i > 0) try w.writeByte(',');
            if (t.plan.steps[t.plan.draw_step[i]].op == .boolean) try std.json.stringify(x != 0, .{}, w) else try std.json.stringify(num(x), .{}, w);
        }
        try w.writeByte(']');
    }
    fn nodes(t: *BranchTrace, id: usize, e: branch.Event, stop: usize) anyerror!void {
        const w = t.out.writer();
        try w.writeByte('[');
        var first = true;
        for (t.plan.steps[0..stop], 0..) |step, k| {
            if (step.source != id) continue;
            if (!first) try w.writeByte(',');
            first = false;
            const slot = t.plan.slot[k];
            switch (step.op) {
                .clone => {
                    try w.writeAll("{\"type\":\"clone\",\"was_forced\":false,\"value\":");
                    try t.nodes(slot, e, stop);
                    try w.writeAll(",\"constraints\":{\"spans\":[");
                    var position: usize = 0;
                    var comma = false;
                    for (t.plan.steps, 0..) |child, key| {
                        if (key > stop) break;
                        if (child.source != slot) continue;
                        if (child.op != .clone) {
                            if (comma) try w.writeByte(',');
                            comma = true;
                            const labels = if (child.op == .boolean) [2][]const u8{ "11831254163728645249", "14264759746430117512" } else [2][]const u8{ "12151622342271564127", "4292566895643532246" };
                            const end = position + @as(usize, @intFromBool(key < stop));
                            try std.json.stringify(.{ labels[0], position, end, false }, .{}, w);
                            try w.writeByte(',');
                            try std.json.stringify(.{ labels[1], position, end, false }, .{}, w);
                        }
                        position += 1;
                    }
                    try w.writeAll("]}}");
                },
                .boolean => try std.json.stringify(.{ .type = "boolean", .value = e.draws[slot] != 0, .was_forced = false, .constraints = .{ .p = 0.5 } }, .{}, w),
                .int => try std.json.stringify(.{ .type = "integer", .value = num(e.draws[slot]), .was_forced = false, .constraints = .{ .min_value = num(step.lo), .max_value = num(step.hi), .weights = null, .shrink_towards = 0 } }, .{}, w),
            }
        }
        try w.writeByte(']');
    }
    fn observe(ctx: ?*anyopaque, e: branch.Event) !void {
        const t: *BranchTrace = @ptrCast(@alignCast(ctx.?));
        const w = t.out.writer();
        if (t.count != 0) try w.writeByte(',');
        t.count += 1;
        if (e.phase == .final) @memcpy(t.final[0..e.draws.len], e.draws);
        try w.print("{{\"phase\":\"{s}\",\"verdict\":\"{s}\",\"draws\":", .{ @tagName(e.phase), @tagName(e.verdict) });
        try t.draws(e.draws);
        if (e.phase == .shrink) try w.print(",\"accepted\":{}", .{e.accepted});
        try w.writeAll(",\"choice_nodes\":");
        if (e.phase == .unreported) return w.writeAll("null}");
        const stop = if (e.verdict == .interrupted) e.children + e.draws.len else t.plan.steps.len;
        try t.nodes(0, e, stop);
        try w.writeByte('}');
    }
};

fn branchRun(a: Allocator, req: J, default_budget: usize) ![]const u8 {
    const raw = get(req, "program");
    const steps = get(raw, "steps");
    if (steps != .array or steps.array.items.len > branch.capacity) return error.InvalidSteps;
    const program = try a.alloc(branch.Step, steps.array.items.len);
    for (steps.array.items, program) |step, *target| {
        if (step != .array) return error.InvalidStep;
        const fields = step.array.items;
        if (fields.len != 2 and fields.len != 4) return error.InvalidStep;
        const op = try str(fields[0]);
        target.* = .{ .op = if (eq(op, "boolean")) .boolean else if (eq(op, "clone")) .clone else if (eq(op, "int")) .int else return error.InvalidStep, .source = std.math.cast(usize, try int(fields[1])) orelse return error.InvalidSource };
        if (target.op == .int) {
            target.lo = try parseInteger(i1096, if (fields.len == 4) fields[2] else get(raw, "lo"));
            target.hi = try parseInteger(i1096, if (fields.len == 4) fields[3] else get(raw, "hi"));
        } else if (fields.len != 2) return error.InvalidStep;
    }
    const plan = try branch.Plan.init(program);
    var t = BranchTrace{ .plan = &plan, .out = std.ArrayList(u8).init(a), .start = try optionalWide(get(raw, "fail_at")), .end = try optionalWide(get(raw, "fail_through")) };
    const w = t.out.writer();
    var buf: tape.Buffer = undefined;
    var s = branch.Settings{ .context = &t, .property = BranchTrace.predicate, .observe = BranchTrace.observe, .shrink = flag(get(raw, "shrink")), .suppress_filter = flag(get(raw, "suppress_filter")), .budget = default_budget };
    if (get(req, "op") != .null and !eq(try str(get(req, "op")), "run")) {
        if (!eq(try str(get(req, "op")), "replay") or t.start == null) return error.InvalidReplay;
        try w.writeAll("{\"event\":");
        const r = try plan.replay(s, try str(get(req, "blob")), &buf);
        try w.print(",\"blob\":\"{s}\"}}", .{r.blob.?});
        return t.out.items;
    }
    s.seed = std.math.cast(u64, try int(get(req, "seed"))) orelse return error.InvalidSeed;
    if (get(req, "budget") != .null) s.budget = std.math.cast(usize, try int(get(req, "budget"))) orelse return error.InvalidBudget;
    if (s.budget > 100000) return error.InvalidBudget;
    try w.writeAll("{\"trace\":[");
    const r = try plan.check(a, s, &buf);
    try w.print("],\"result\":{{\"status\":\"{s}\"", .{@tagName(r.status)});
    if (r.status == .health_check) try w.writeAll(",\"check\":\"filter_too_much\"");
    if (r.blob) |blob| {
        try w.print(",\"blob\":\"{s}\",\"draws\":", .{blob});
        try t.draws(t.final[0..plan.draws]);
    }
    try w.writeAll("}}");
    return t.out.items;
}
