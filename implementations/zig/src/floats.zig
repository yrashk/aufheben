// Hegel's category schedule and endpoint choices. See LICENSE.hegel.
const std = @import("std");
const Stream = @import("stream.zig");
const tape = @import("tape.zig");
const math = std.math;
const inf = math.inf(f64);
const largest64 = math.floatMax(f64);
const sign: u64 = 1 << 63;
const mask: u64 = (1 << 52) - 1;

fn bits(x: f64) u64 {
    return @bitCast(x);
}
fn fromBits(x: u64) f64 {
    return @bitCast(x);
}
fn real(x: anytype) f64 {
    return @floatFromInt(x);
}
fn flip(r: *Stream) bool {
    return r.word() >> 63 != 0;
}
fn bit(n: anytype) u64 {
    return @as(u64, 1) << @intCast(n);
}
fn power(e: i32) f64 {
    return fromBits(@as(u64, @intCast(1023 + e)) << 52);
}

// Inclusive u64 draw. Consume a second word only near a rounding boundary.
fn between(r: *Stream, low: u64, high: u64) u64 {
    const n = high - low + 1;
    const v = @as(u128, r.word()) * n;
    const rem: u64 = @truncate(v);
    const result = low + @as(u64, @intCast(v >> 64));
    if (rem > 0 -% n) {
        const correction = (@as(u128, r.word()) * n) >> 64;
        return result + @as(u64, @intCast((rem + correction) >> 64));
    }
    return result;
}

fn band(r: *Stream, a: f64, b: f64) ?f64 {
    if (a > b) return null;
    const lo = bits(a);
    const hi = bits(b);
    const base = between(r, lo >> 52, hi >> 52) << 52;
    return fromBits(between(r, @max(lo, base), @min(hi, base + mask)));
}

fn simplestPositive(low: f64, high: f64) f64 {
    if (@ceil(low) <= high) return @ceil(low);
    var n = bits(high);
    while (n & mask != 0 and (n & (n - 1)) >= bits(low)) n &= n - 1;
    return fromBits(n);
}

pub const Draw = struct {
    raw: f64,
    value: f64,
    pub fn encode(self: Draw, buf: *[40]u8) []const u8 {
        return tape.encodeFloat(self.raw, buf);
    }
};

const Mode = union(enum) {
    range: [2]f64,
    near_one,
    power_of_two,
    integral,
    half,
};

pub const Domain = struct {
    low: f64,
    high: f64,
    normal: f64,
    tiny: f64,
    largest: f64,
    minimum: f64,
    mantissa: usize,
    exponent: i32,

    pub fn init(width: usize, low: f64, high: f64) !Domain {
        if (width != 32 and width != 64) return error.InvalidWidth;
        if (!(low <= high) or (bits(low) == 0 and bits(high) == sign)) return error.InvalidBounds;
        const narrow = width == 32;
        if (narrow and (low != @as(f32, @floatCast(low)) or high != @as(f32, @floatCast(high)))) return error.InvalidBounds;
        const normal: f64 = if (narrow) math.floatMin(f32) else math.floatMin(f64);
        const tiny: f64 = if (narrow) 0x1p-149 else 0x1p-1074;
        return .{ .low = low, .high = high, .normal = normal, .tiny = tiny, .largest = if (narrow) math.floatMax(f32) else largest64, .minimum = if (low < normal and high > -normal) tiny else normal, .mantissa = if (narrow) 23 else 52, .exponent = if (narrow) 127 else 1023 };
    }
    pub fn allowNan(d: Domain) bool {
        return d.low == -inf and d.high == inf;
    }
    pub fn allowInfinity(d: Domain) bool {
        return d.low == -inf or d.high == inf;
    }
    fn valid(d: Domain, x: f64) bool {
        if (math.isNan(x)) return d.allowNan();
        if (x < d.low or x > d.high) return false;
        if (x == 0) return if (bits(x) == sign) bits(d.low) != 0 else bits(d.high) != sign;
        return @abs(x) >= d.minimum;
    }
    fn simplest(d: Domain) f64 {
        if (d.low > 0) return simplestPositive(@max(d.low, d.minimum), d.high);
        if (d.high < 0) return -simplestPositive(@max(-d.high, d.minimum), -d.low);
        return if (d.high == 0) d.high else 0;
    }
    fn nativeBits(d: Domain, x: f64) u64 {
        if (d.mantissa == 52) return bits(x);
        return @as(u32, @bitCast(@as(f32, @floatCast(x))));
    }
    fn nativeReal(d: Domain, x: u64) f64 {
        if (d.mantissa == 52) return fromBits(x);
        return @as(f32, @bitCast(@as(u32, @intCast(x))));
    }
    fn nextUp(d: Domain, x: f64) f64 {
        if (d.mantissa == 52 and bits(x) == sign) return 0;
        if (x == 0) return d.tiny;
        const n = d.nativeBits(x);
        return d.nativeReal(if (x < 0) n - 1 else n + 1);
    }
    fn pick(d: Domain, r: *Stream, xs: []const f64) ?f64 {
        var pool: [6]f64 = undefined;
        var size: usize = 0;
        outer: for (xs) |x| {
            if (!d.valid(x)) continue;
            for (pool[0..size]) |v| if (bits(v) == bits(x)) continue :outer;
            pool[size] = x;
            size += 1;
        }
        return if (size == 0) null else pool[r.index(size)];
    }
    fn magnitude(d: Domain, r: *Stream, a: f64, b: f64, mode: Mode) ?f64 {
        const m = d.mantissa;
        switch (mode) {
            .range => |bounds| return band(r, @max(a, bounds[0]), @min(b, bounds[1])),
            .integral, .half => {
                const half = mode == .half;
                const shift: f64 = if (half) 0.5 else 0;
                const l = @max(@ceil(a - shift), @as(f64, if (half) 0 else 1));
                const h = @min(@floor(b - shift), real(if (half) bit(m) - 1 else bit(m + 1)));
                if (l > h) return null;
                const lo: u64 = @intFromFloat(l);
                const hi: u64 = @intFromFloat(h);
                const min_bits: usize = 64 - @clz(lo);
                const k = min_bits + r.index(65 - @clz(hi) - min_bits);
                return real(between(r, @max(lo, bit(k) >> 1), @min(hi, bit(k) - 1))) + shift;
            },
            .near_one, .power_of_two => {
                const lo = d.nativeBits(a);
                const hi = d.nativeBits(@min(b, d.largest));
                if (mode == .near_one) {
                    const one = d.nativeBits(1);
                    const span = bit(m - 1 - r.index(m));
                    var sides = [2][2]u64{ .{ one, one + span - 1 }, .{ one - 2 * span + 1, one - 1 } };
                    if (flip(r)) std.mem.swap([2]u64, &sides[0], &sides[1]);
                    for (sides) |side| {
                        const x = @max(side[0], lo);
                        const y = @min(side[1], hi);
                        if (x <= y) return d.nativeReal(between(r, x, y));
                    }
                } else {
                    const shift: u6 = @intCast(m);
                    const first = @max(1, (lo + bit(m) - 1) >> shift);
                    if (first <= hi >> shift) {
                        const v = between(r, first, hi >> shift) << shift;
                        return d.nativeReal(v - @as(u64, @intFromBool(flip(r) and v > lo)));
                    }
                }
                return null;
            },
        }
    }
    fn signed(d: Domain, r: *Stream, mode: Mode) ?f64 {
        const first = flip(r);
        for ([_]bool{ first, !first }) |negative| {
            const a = @max(d.minimum, if (negative) -d.high else d.low);
            const b = @min(largest64, if (negative) -d.low else d.high);
            if (a <= b) {
                const x = d.magnitude(r, a, b, mode) orelse continue;
                return if (negative) -x else x;
            }
        }
        return null;
    }
    fn category(d: Domain, r: *Stream, i: usize) ?f64 {
        const low = d.low;
        const high = d.high;
        const e = d.exponent;
        switch (i) {
            0 => return d.pick(r, &.{ low, high, d.nextUp(low), low + 1, high - 1, -d.nextUp(-high) }),
            1 => return d.signed(r, .{ .range = .{ d.normal, fromBits(bits(0.1) - 1) } }),
            2 => return d.signed(r, .{ .range = .{ d.tiny, d.normal - d.tiny } }),
            3 => return d.signed(r, .near_one),
            4 => return d.signed(r, .integral),
            5 => return d.signed(r, .half),
            6 => return d.signed(r, .{ .range = .{ power(e), d.largest } }),
            7, 8 => {
                const k = @divExact(if (i == 7) 1 + e else 1 - e, 2);
                return d.signed(r, .{ .range = .{ power(if (i == 7) k - 1 else k - 2), fromBits(bits(power(k + 1)) - 1) } });
            },
            9 => if (d.allowNan()) {
                const s: u64 = if (flip(r)) sign else 0;
                const payload = if (flip(r)) bit(51) else between(r, 1, mask);
                return fromBits(s | bits(inf) | payload);
            },
            10 => return d.pick(r, &.{ inf, -inf }),
            11 => return d.pick(r, &.{ d.largest, -d.largest }),
            12 => {
                const limit = real(bit(d.mantissa + 1));
                return d.pick(r, &.{ limit, -limit });
            },
            13 => return d.pick(r, &.{ 0.0, -0.0 }),
            14 => return d.signed(r, .power_of_two),
            15 => {
                const decimal = flip(r);
                const q = if (decimal) math.pow(u64, 10, 1 + r.index(8)) else 2 * between(r, 1, 500) + 1;
                var n = between(r, 1, if (decimal) 100 * q else 300);
                if (n % (if (decimal) 5 else q) == 0) n += 1;
                const value = real(n) / real(q);
                const x = if (flip(r)) -value else value;
                if (d.valid(x)) return x;
                if (d.valid(-x)) return -x;
                if (math.isFinite(high - low)) {
                    const denom = 2 * between(r, 1, 500) + 1;
                    return low + (high - low) * (real(between(r, 1, denom - 1)) / real(denom));
                }
            },
            else => {},
        }
        return null;
    }
    fn sample(d: Domain, r: *Stream) f64 {
        const u = r.unit();
        var cut: f64 = 0;
        for (r.float_weights, 0..) |w, i| {
            cut += w;
            if (u < cut) {
                if (d.category(r, i)) |x| if (d.valid(x)) return x;
                break;
            }
        }
        if (flip(r)) {
            if (d.signed(r, .{ .range = .{ d.minimum, largest64 } })) |v| return v;
        }
        const t = r.unit();
        const x = @max(d.low, -largest64) * (1 - t) + @min(d.high, largest64) * t;
        return if (d.valid(x)) x else d.simplest();
    }
    fn project(d: Domain, x: f64) f64 {
        if (d.mantissa == 52 or !math.isFinite(x)) return x;
        const small: f32 = @floatCast(x);
        if (math.isFinite(small)) return small;
        // Finite overflow maps the original mantissa into the finite interval.
        const a = @max(d.low, -d.largest);
        const b = @min(d.high, d.largest);
        return @as(f32, @floatCast(a + (b - a) * (real(bits(x) & mask) / real(mask))));
    }
    pub fn draw(d: Domain, r: ?*Stream) Draw {
        const raw = if (r) |stream| d.sample(stream) else d.simplest();
        return .{ .raw = raw, .value = d.project(raw) };
    }
    pub fn replay(d: Domain, blob: []const u8) !Draw {
        const raw = try tape.readFloat(blob);
        if (!d.valid(raw)) return error.InvalidReplay;
        return .{ .raw = raw, .value = d.project(raw) };
    }
};

pub const Generator = struct {
    domain: Domain,
    root: Stream,
    minimal: bool,
    remaining: usize,
    pub fn init(seed: u64, budget: usize, domain: Domain) !Generator {
        if (budget == 0) return error.InvalidBudget;
        return .{ .root = Stream.root(seed), .minimal = budget > 1, .remaining = budget, .domain = domain };
    }
    pub fn next(g: *Generator) ?Draw {
        if (g.remaining == 0) return null;
        g.remaining -= 1;
        if (g.minimal) {
            g.minimal = false;
            return g.domain.draw(null);
        }
        var r = g.root.child();
        return g.domain.draw(&r);
    }
};

test "finite binary32 overflow projects the raw choice and replays from its original tape" {
    const d = try Domain.init(32, -inf, inf);
    var g = try Generator.init(9, 1, d);
    const x = g.next().?;
    try std.testing.expect(g.next() == null);
    try std.testing.expectEqual(@as(u64, 0x47ed891d20000000), bits(x.value));
    try std.testing.expect(x.raw < -math.floatMax(f32));
    var buf: [40]u8 = undefined;
    const blob = x.encode(&buf);
    try std.testing.expectEqualStrings("AAEAAAACNQXqTEdiT84=", blob);
    try std.testing.expectEqual(x, try d.replay(blob));
    const positive = try Domain.init(32, 0, inf);
    try std.testing.expectError(error.InvalidReplay, positive.replay(blob));
}

test "negative zero and NaN payloads survive standalone replay" {
    var buf: [40]u8 = undefined;
    try std.testing.expectError(error.InvalidBounds, Domain.init(64, 0.0, -0.0));
    const negative = try Domain.init(64, -0.0, -0.0);
    const positive = try Domain.init(64, 0.0, 0.0);
    const zero = negative.draw(null).encode(&buf);
    try std.testing.expectEqual(sign, bits((try negative.replay(zero)).value));
    try std.testing.expectError(error.InvalidReplay, positive.replay(zero));
    const payload: u64 = 0xfff8000000000012;
    const blob = tape.encodeFloat(fromBits(payload), &buf);
    const full = try Domain.init(64, -inf, inf);
    try std.testing.expectEqual(payload, bits((try full.replay(blob)).value));
    try std.testing.expectError(error.InvalidReplay, negative.replay(blob));
}

test "subnormal seam respects bounds, budget and raw replay" {
    const d = try Domain.init(32, 0x1p-149, 0x1p-126);
    try std.testing.expectError(error.InvalidBounds, Domain.init(32, 0x1p-150, 1));
    var g = try Generator.init(124, 128, d);
    var buf: [40]u8 = undefined;
    for (0..128) |_| {
        const x = g.next().?;
        try std.testing.expect(d.valid(x.value));
        try std.testing.expectEqual(x, try d.replay(x.encode(&buf)));
    }
    try std.testing.expect(g.next() == null);
}
