// Size sampling and scalar ordering follow Hegel (MIT, see LICENSE.hegel).
const tape = @import("tape.zig");
const std = @import("std");
const Stream = @import("stream.zig");
const strings = @import("string_constants.zig").strings;
const Interval = [2]u32;
const Allocator = std.mem.Allocator;

pub const Filter = struct {
    low: u32 = 0,
    high: u32 = 0x10ffff,
    limit: u32 = 0x10ffff,
    include: []const u8 = "",
    exclude: []const u8 = "",
};

pub const Kind = union(enum) {
    binary,
    text: ?[]const u8,
    characters: Filter,
};

fn before(_: void, x: Interval, y: Interval) bool {
    return x[0] < y[0];
}

fn intervals(a: Allocator, kind: Kind) ![]const Interval {
    var ranges = std.ArrayList(Interval).init(a);
    const filter = switch (kind) {
        .binary => return &.{},
        .text => |alphabet| if (alphabet) |s| Filter{ .include = s, .low = 1, .high = 0 } else Filter{},
        .characters => |f| f,
    };
    var exclude = (try std.unicode.Utf8View.init(filter.exclude)).iterator();
    var removed = std.ArrayList(u32).init(a);
    while (exclude.nextCodepoint()) |c| try removed.append(c);
    std.mem.sort(u32, removed.items, {}, std.sort.asc(u32));
    for ([_]Interval{ .{ 0, 0xd7ff }, .{ 0xe000, 0x10ffff } }) |span| {
        var low = @max(span[0], filter.low);
        const high = @min(span[1], filter.high, filter.limit);
        for (removed.items) |c| {
            if (c < low or c > high) continue;
            if (low < c) try ranges.append(.{ low, c - 1 });
            low = c + 1;
        }
        if (low <= high) try ranges.append(.{ low, high });
    }
    var include = (try std.unicode.Utf8View.init(filter.include)).iterator();
    while (include.nextCodepoint()) |c| {
        if (c > filter.limit or std.mem.indexOfScalar(u32, removed.items, c) != null) return error.InvalidAlphabet;
        try ranges.append(.{ c, c });
    }
    std.mem.sort(Interval, ranges.items, {}, before);
    var n: usize = 0;
    for (ranges.items) |r| {
        if (n != 0 and ranges.items[n - 1][1] + 1 >= r[0]) {
            ranges.items[n - 1][1] = @max(r[1], ranges.items[n - 1][1]);
        } else {
            ranges.items[n] = r;
            n += 1;
        }
    }
    return ranges.items[0..n];
}

const Domain = struct {
    ranges: []const Interval,
    size: usize = 0,
    start: usize = 0,
    stop: usize = 0,

    fn init(ranges: []const Interval) Domain {
        var d = Domain{ .ranges = ranges };
        for (ranges) |r| {
            d.size += r[1] + 1 - r[0];
            d.start += @min(r[1] + 1, 48) -| r[0];
            d.stop += @min(r[1] + 1, 90) -| r[0];
        }
        d.stop = @min(d.size, d.stop + 1);
        return d;
    }
    fn at(d: Domain, i: usize) u21 {
        var p = if (i < d.stop - d.start) i + d.start else if (i < d.stop) d.stop - 1 - i else i;
        for (d.ranges) |r| {
            const n = r[1] + 1 - r[0];
            if (p < n) return @intCast(r[0] + p);
            p -= n;
        }
        unreachable;
    }
    fn contains(d: Domain, text: []const u8) bool {
        var it = std.unicode.Utf8View.initUnchecked(text).iterator();
        while (it.nextCodepoint()) |x| {
            for (d.ranges) |r| {
                if (x >= r[0] and x <= r[1]) break;
            } else return false;
        }
        return true;
    }
    fn sample(d: Domain, s: *Stream) u21 {
        const p = if (d.size <= 256) s.index(d.size) else if (s.unit() < 0.2) 256 + s.index(d.size - 256) else s.index(256);
        return d.at(p);
    }
};

/// Prepare the domain and edge cases in a caller-owned arena. Values remain
/// valid for the lifetime of that arena. Each successful next is one case.
pub const Generator = struct {
    arena: Allocator,
    root: Stream,
    remaining: usize,
    minimal: bool,
    minimum: usize,
    maximum: usize,
    binary: bool,
    domain: Domain,
    pool: []const []const u8,

    pub fn init(a: Allocator, seed: u64, budget: usize, kind: Kind, low: usize, high: usize) !Generator {
        if (budget == 0 or low > high or high > 1024 or (kind == .characters and (low != 1 or high != 1))) return error.InvalidBounds;
        const d = Domain.init(try intervals(a, kind));
        var pool = std.ArrayList([]const u8).init(a);
        if (kind == .binary) {
            const zeros = try a.alloc(u8, low);
            @memset(zeros, 0);
            try pool.append(zeros);
            if (low == 0 and high > 0) try pool.append("\x00");
            if (low <= 1 and high >= 1) try pool.append("\xff");
        } else if (d.size == 0) {
            if (low != 0) return error.InvalidAlphabet;
            try pool.append("");
        } else {
            var first: [4]u8 = undefined;
            const n = try std.unicode.utf8Encode(d.at(0), &first);
            for ([_]usize{ low, 0, 1, 2 }, 0..) |count, i| {
                if (count < low or count > high or (i == 1 and high == 0)) continue;
                const value = try a.alloc(u8, n * count);
                for (0..count) |j| @memcpy(value[j * n ..][0..n], first[0..n]);
                try pool.append(value);
            }
            for (strings) |s| {
                const len = try std.unicode.utf8CountCodepoints(s);
                if (len >= low and len <= high and d.contains(s)) try pool.append(s);
            }
        }
        const empty = kind != .binary and d.size == 0;
        return .{ .arena = a, .root = Stream.root(seed), .remaining = if (empty) 1 else budget, .minimal = budget > 1 or empty, .minimum = low, .maximum = high, .binary = kind == .binary, .domain = d, .pool = pool.items };
    }

    pub fn replay(g: *const Generator, blob: []const u8) !tape.SizedReplay {
        const result = try tape.readSized(g.arena, blob, g.binary, !g.binary and g.ranges().len == 0, g.minimum, g.maximum);
        if (!g.binary and !g.domain.contains(result.value)) return error.InvalidReplay;
        return result;
    }

    pub fn ranges(g: *const Generator) []const Interval {
        return g.domain.ranges;
    }

    fn length(g: *const Generator, s: *Stream) usize {
        const delta = g.maximum - g.minimum;
        if (delta == 0) return g.minimum;
        const u = s.unit();
        if (u == 0) return g.maximum;
        const mean = @min(@as(f64, @floatFromInt(@max(g.minimum, 5))), @as(f64, @floatFromInt(delta)) / 2);
        const extra: usize = @intFromFloat(@log(u) / @log(1 - 1 / (2 + mean)));
        return @min(g.maximum, g.minimum + extra);
    }

    pub fn next(g: *Generator) !?[]const u8 {
        if (g.remaining == 0) return null;
        g.remaining -= 1;
        if (g.minimal) {
            g.minimal = false;
            return g.pool[0];
        }
        var stream = g.root.child();
        return try g.draw(&stream);
    }

    pub fn draw(g: *const Generator, rng: ?*Stream) ![]const u8 {
        const s = rng orelse return g.pool[0];
        if (s.unit() < @min(0.5, @as(f64, @floatFromInt(g.pool.len)) * 0.01)) return g.pool[s.index(g.pool.len)];
        if (g.binary) {
            const bytes = try g.arena.alloc(u8, g.length(s));
            for (bytes) |*b| b.* = @truncate(s.word() >> 32);
            return bytes;
        }
        var subset: [10]u21 = undefined;
        const count = 1 + s.index(@min(10, g.domain.size));
        for (subset[0..count]) |*c| c.* = g.domain.sample(s);
        const n = g.length(s);
        const buf = try g.arena.alloc(u8, n * 4);
        var used: usize = 0;
        for (0..n) |_| used += try std.unicode.utf8Encode(subset[s.index(count)], buf[used..]);
        return buf[0..used];
    }
};

test "binary case lengths and default zero" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var bytes = try Generator.init(arena.allocator(), 1452054, 128, .binary, 255, 766);
    var varied = false;
    for (0..128) |i| {
        const xs = (try bytes.next()).?;
        try std.testing.expect(xs.len >= 255 and xs.len <= 766);
        if (i == 0) try std.testing.expectEqualSlices(u8, &([_]u8{0} ** 255), xs);
        if (xs.len > 255) varied = true;
    }
    try std.testing.expect(varied and try bytes.next() == null);
}

test "text is scalar sized and ordered across gaps" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var text = try Generator.init(arena.allocator(), 44, 64, .{ .text = "a!0🙂🙂" }, 2, 12);
    try std.testing.expectEqualStrings("00", (try text.next()).?);
    while (try text.next()) |xs| {
        const n = try std.unicode.utf8CountCodepoints(xs);
        try std.testing.expect(n >= 2 and n <= 12 and text.domain.contains(xs));
    }
    var empty = try Generator.init(arena.allocator(), 11, 32, .{ .text = "" }, 0, 4);
    try std.testing.expectEqualStrings("", (try empty.next()).?);
    try std.testing.expect(try empty.next() == null);
}

test "character filters split around surrogates and exclude scalars" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var chars = try Generator.init(arena.allocator(), 31, 128, .{ .characters = .{ .low = 0xd7ff, .high = 0xe001, .include = "A", .exclude = "\u{e000}" } }, 1, 1);
    try std.testing.expectEqual(3, chars.domain.size);
    while (try chars.next()) |xs| {
        try std.testing.expectEqual(1, try std.unicode.utf8CountCodepoints(xs));
        try std.testing.expect(chars.domain.contains(xs));
    }
}

test "sized replay validates tags, lengths and Unicode membership" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const b = try Generator.init(arena.allocator(), 1, 1, .binary, 2, 2);
    const t = try Generator.init(arena.allocator(), 1, 1, .{ .text = "🙂" }, 1, 1);
    const x = try Generator.init(arena.allocator(), 1, 1, .{ .text = "x" }, 1, 1);
    const bytes = "AAEAAAADAgAAAAD/";
    const smile = "AAEAAAAEAQAAAEL2AQA=";
    try std.testing.expectEqualStrings("\x00\xff", (try b.replay(bytes)).value);
    try std.testing.expectEqualStrings("🙂", (try t.replay(smile)).value);
    try std.testing.expectError(error.BadTape, t.replay("AAEAAAAEAQAAAADYAAA="));
    try std.testing.expectError(error.BadTape, b.replay(smile));
    try std.testing.expectError(error.InvalidReplay, x.replay(smile));
    try std.testing.expectError(error.InvalidReplay, b.replay("AAEAAAADAAAAAA=="));
    try std.testing.expectError(error.BadTape, b.replay("AAAAAAA="));
}
