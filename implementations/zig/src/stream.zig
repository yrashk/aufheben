// SplitMix64, xoshiro256++ and case-local distributions. See LICENSE.hegel.
const std = @import("std");
const Stream = @This();
state: [4]u64,
weights: [4]f64 = undefined,
float_weights: [17]f64 = undefined,

pub fn root(seed: u64) Stream {
    var s: Stream = .{ .state = undefined };
    for (&s.state, 1..) |*w, i| {
        var x = seed +% (@as(u64, @intCast(i)) *% 0x9e3779b97f4a7c15);
        x = (x ^ (x >> 30)) *% 0xbf58476d1ce4e5b9;
        x = (x ^ (x >> 27)) *% 0x94d049bb133111eb;
        w.* = x ^ (x >> 31);
    }
    return s;
}

pub fn word(s: *Stream) u64 {
    const a, const b, const c, const d = s.state;
    const result = std.math.rotl(u64, a +% d, 23) +% a;
    s.state = .{ a ^ d ^ b, b ^ c ^ a, c ^ a ^ (b << 17), std.math.rotl(u64, d ^ b, 45) };
    return result;
}

pub fn index(s: *Stream, n: usize) usize {
    var v = (s.word() >> 32) * n;
    if ((v & 0xffffffff) > 0x100000000 - n) v += ((s.word() >> 32) * n) >> 32;
    return @intCast(v >> 32);
}

fn real(n: anytype) f64 {
    return @floatFromInt(n);
}
pub fn unit(s: *Stream) f64 {
    return real(s.word() >> 11) * 0x1p-53;
}

fn gamma(s: *Stream, a: f64) f64 {
    if (a < 1) {
        const larger = s.gamma(a + 1);
        return larger * std.math.pow(f64, s.unit(), 1 / a);
    }
    const d = a - 1.0 / 3.0;
    const c = 1 / @sqrt(9 * d);
    while (true) {
        const radius = @sqrt(-2 * @log(1 - s.unit()));
        const x = radius * @cos(2 * std.math.pi * s.unit());
        const t = 1 + c * x;
        if (t <= 0) continue;
        const v = t * t * t;
        const u = s.unit();
        if (u < 1 - 0.0331 * x * x * x * x or @log(u) < 0.5 * x * x + d * (1 - v + @log(v))) return d * v;
    }
}

// A clone inherits the parameters of its case. Only a fresh case resamples them.
pub fn fork(parent: *Stream) Stream {
    var s = parent.*;
    for (&s.state) |*w| w.* = parent.word();
    return s;
}

pub fn child(parent: *Stream) Stream {
    var s = parent.fork();
    var total: f64 = 0;
    for (&s.weights, [_]f64{ 0.08, 0.8, 0.12, 2.2 }) |*w, a| {
        w.* = s.gamma(a);
        total += w.*;
    }
    for (&s.weights) |*w| w.* /= total;
    // The oracle prepares floating point parameters even on integer-only paths.
    total = 0;
    for (&s.float_weights, 0..) |*w, i| {
        w.* = s.gamma(if (i == 16) 4 else if (i >= 9 and i <= 13) 0.125 else 0.25);
        total += w.*;
    }
    for (&s.float_weights) |*w| w.* /= total;
    return s;
}

// Continuation draws use the low byte, unlike public booleans.
pub fn continueCollection(s: *Stream, p: f64) bool {
    const cutoff: u64 = @intFromFloat(std.math.clamp(256 * (1 - p), 1, 255));
    return (s.word() & 255) >= cutoff;
}

pub fn boolean(s: *Stream, p: f64) bool {
    if (p == 0 or p == 1) return p == 1;
    return s.word() < @as(u64, @intFromFloat(p * 0x1p64));
}

const Pool = struct {
    xs: [560]i128 = undefined,
    len: usize = 0,
    fn add(pool: *Pool, x: i128) void {
        pool.xs[pool.len] = x;
        pool.len += 1;
    }
    fn sorted(pool: *Pool) void {
        std.mem.sort(i128, pool.xs[0..pool.len], {}, std.sort.asc(i128));
        var n: usize = 0;
        for (pool.xs[0..pool.len]) |x| {
            if (n == 0 or pool.xs[n - 1] != x) {
                pool.xs[n] = x;
                n += 1;
            }
        }
        pool.len = n;
    }
    fn landmarks(pool: *Pool, x: i128) void {
        for ([_]i128{ x - 1, x, x + 1 }) |v| {
            pool.add(v);
            pool.add(-v);
        }
    }
    fn subset(pool: *Pool, all: *const Pool, lo: i128, hi: i128) void {
        for (all.xs[0..all.len]) |x| {
            if (x > hi) break;
            if (x >= lo) pool.add(x);
        }
    }
};

const special = blk: {
    @setEvalBranchQuota(500000);
    var pool = Pool{};
    for (0..17) |j| pool.add(@as(i128, j) - 8);
    for (4..14) |j| {
        const x = @as(i128, 1) << j;
        for ([_]i128{ x, x - 1, -x, 1 - x }) |v| pool.add(v);
    }
    for ([_]u7{ 15, 31, 63 }) |j| {
        const x = @as(i128, 1) << j;
        pool.add(-x);
        pool.add(x - 1);
    }
    pool.sorted();
    break :blk pool;
};
const diffuse = blk: {
    @setEvalBranchQuota(500000);
    var pool = Pool{};
    for (16..66) |i| pool.landmarks(@as(i128, 1) << i);
    var n: i128 = 1;
    var f: i128 = 1;
    for (1..21) |i| {
        n *= 10;
        f *= i;
        if (i >= 5 and i <= 19) pool.landmarks(n);
        if (i >= 9) pool.landmarks(f);
    }
    for ([_]i128{ 510510, 6469693230, 304250263527210, 32589158477190044730 }) |x| pool.landmarks(x);
    pool.sorted();
    break :blk pool;
};

const edge = 0.4544300216602538;
const beta = 0.09113995667949251;
const alpha = 1.5128493557095921;
const right = 0.6996197804195076;
fn cdf(x: f64) f64 {
    if (@abs(x) <= 256) return edge + beta * ((x + 256) / 512);
    const z = @log2(1 + @abs(x)) / 13;
    const outer = 0.5 + std.math.copysign(@as(f64, 0.5), x) * (z / @sqrt(2 + z * z));
    return if (x < 0) alpha * outer else edge + beta + alpha * (outer - right);
}

// SunPro positive-tail reduction, see LICENSE.expm1.
fn expm1(v: f64) f64 {
    const k = @round(v * 1.4426950408889634);
    const hi = v - k * 0.6931471803691238;
    const lo = k * 1.9082149292705877e-10;
    const x = hi - lo;
    const c = hi - x - lo;
    const h = 0.5 * x * x;
    var poly: f64 = 0;
    for ([_]f64{ -2.0109921818362437e-7, 4.008217827329362e-6, -7.936507578674879e-5, 0.0015873015872548146, -0.03333333333333313, 1 }) |a| poly = a + h * poly;
    const t = 3 - poly * 0.5 * x;
    const e = x * (h * ((poly - t) / (6 - x * t)) - c) - c - h;
    const scale = @exp2(k);
    if (k > 56) return (x - e + 1) * scale - 1;
    if (k < 20) return (x - e + (1 - 1 / scale)) * scale;
    return (x - (e + 1 / scale) + 1) * scale;
}
fn inverse(u: f64) f64 {
    if (u > edge and u < edge + beta) return -256 + 512 * ((u - edge) / beta);
    const p = if (u <= edge) u / alpha else right + (u - edge - beta) / alpha;
    const y = 13 * ((2 * p - 1) / @sqrt(2 * p * (1 - p)));
    return std.math.copysign(expm1(@abs(y) * std.math.ln2), y);
}

fn product(s: *Stream, n: u128) u256 {
    const low = s.word();
    const v = (@as(u128, s.word()) << 64) | low;
    return @as(u256, v) * n;
}

pub fn integer(s: *Stream, lo: i128, hi: i128) i128 {
    if (lo == hi) return lo;
    const u = s.unit();
    const a, const b, const c, _ = s.weights;
    var pool = Pool{};
    const span = @as(i256, hi) - lo;
    if (span < 256) {
        pool.add(lo);
        pool.add(hi);
        pool.subset(&special, lo, hi);
        pool.subset(&diffuse, lo, hi);
        pool.sorted();
        if (u < @min(0.5, 0.01 * real(pool.len))) return pool.xs[s.index(pool.len)];
    } else {
        if (u < a) return ([_]i128{ lo, hi, lo + 1, hi - 1 })[s.index(4)];
        if (u < a + b) pool.subset(&special, lo, hi);
        if (pool.len == 0 and u < a + b + c) pool.subset(&diffuse, lo, hi);
        if (pool.len != 0) return pool.xs[s.index(pool.len)];
    }
    const l = cdf(real(lo) - 0.5);
    const h = cdf(real(hi) + 0.5);
    if (h - l < 1e-13) {
        // A full-width interval crosses zero, so its CDF never degenerates.
        const n: u128 = @intCast(span + 1);
        var x = s.product(n);
        if (@as(u128, @truncate(x)) > 0 -% n) x += s.product(n) >> 128;
        return @intCast(@as(i256, lo) + @as(i256, @intCast(x >> 128)));
    }
    const x = @round(inverse(l + s.unit() * (h - l)));
    if (x >= 0x1p127) return hi;
    if (x <= -0x1p127) return lo;
    return std.math.clamp(@as(i128, @intFromFloat(x)), lo, hi);
}

// The large-integer distribution switches on either endpoint, even in a
// two-value window. Draw a bit width, then fill the mantissa byte by byte.
pub fn wideInteger(s: *Stream, lo: i1096, hi: i1096) i1096 {
    if (lo == hi) return lo;
    if (lo >= std.math.minInt(i128) and hi <= std.math.maxInt(i128))
        return s.integer(@intCast(lo), @intCast(hi));
    const u = s.unit();
    const a = s.weights[0];
    if (u < a) {
        const n: usize = if (hi == lo + 1) 2 else if (hi == lo + 2) 3 else 4;
        return ([_]i1096{ lo, hi, lo + 1, hi - 1 })[s.index(n)];
    }
    const width: usize = @min(128, 1096 - @clz(@as(u1096, @bitCast(hi)) -% @as(u1096, @bitCast(lo))));
    if (s.landmark(lo, hi, width, u)) |v| return v;
    const center = std.math.clamp(@as(i1096, 0), lo, hi);
    const below = @abs(lo - center);
    const above = @abs(hi - center);
    const span = @max(below, above);
    const magnitude = s.wideMagnitude(span);
    if (magnitude <= below and (magnitude > above or s.word() >> 63 != 0))
        return center -% @as(i1096, @bitCast(magnitude));
    return center + @as(i1096, @intCast(magnitude));
}

pub fn landmark(s: *Stream, lo: i1096, hi: i1096, width: usize, u: f64) ?i1096 {
    const a, const b, const c, _ = s.weights;
    if (u < a + b) {
        var pool = Pool{};
        for (special.xs[0..special.len]) |x| {
            if (lo <= x and x <= hi) pool.add(x);
        }
        if (pool.len != 0) return pool.xs[s.index(pool.len)];
    }
    if (u < a + b + c) {
        var powers: [256]i1096 = undefined;
        var n: usize = 0;
        for (0..2 * width) |i| {
            const power = @as(i1096, 1) << @intCast(if (i < width) width - i else i - width + 1);
            const x = if (i < width) -power else power;
            if (x >= lo and x <= hi) {
                powers[n] = x;
                n += 1;
            }
        }
        if (n > 0) return powers[s.index(n)];
    }
    return null;
}

pub fn wideMagnitude(s: *Stream, span: u1096) u1096 {
    const lower = cdf(-0.5);
    const x = inverse(lower + s.unit() * (cdf(boundedReal(span) + 0.5) - lower));
    const size: u1096 = if (!std.math.isFinite(x)) span else @intFromFloat(@floor(x + 0.5));
    const width = 1096 - @clz(@min(span, size));
    var magnitude: u1096 = 0;
    if (width > 0) {
        const floor = @as(u1096, 1) << @intCast(width - 1);
        const room = @min(floor - 1, span - floor);
        const bits = 1096 - @clz(room);
        while (true) {
            var v: u1096 = 0;
            var i: usize = 0;
            while (i < bits) : (i += 8) v |= @as(u1096, (s.word() >> 32) & 255) << @intCast(i);
            v &= (@as(u1096, 1) << @intCast(bits)) - 1;
            if (v <= room) {
                magnitude = floor + v;
                break;
            }
        }
    }
    return magnitude;
}

// Clamp before conversion. An oversized limb count can overflow the
// exponent while Zig lowers an integer wider than binary64.
fn boundedReal(span: u1096) f64 {
    if (span >> 1024 != 0) return std.math.floatMax(f64);
    return @min(real(span), std.math.floatMax(f64));
}
