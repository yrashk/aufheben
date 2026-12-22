// Version-1 integer and Boolean records. Integers use little-endian two's complement.
const std = @import("std");
const codec = std.base64.standard;
pub const Choice = union(enum) { integer: i128, boolean: bool };
pub const capacity = 129; // 64 elements plus all continuation markers
const max_raw = 4 + capacity * 22;
pub const Buffer = [codec.Encoder.calcSize(max_raw + 1)]u8;
pub const Records = struct {
    items: [capacity]Choice = undefined,
    len: usize = 0,

    pub fn append(self: *Records, item: Choice) void {
        self.items[self.len] = item;
        self.len += 1;
    }

    pub fn at(self: *const Records, i: usize) !Choice {
        if (i >= self.len) return error.InvalidReplay;
        return self.items[i];
    }

    pub fn encode(self: *const Records, output: []u8) []const u8 {
        var data: [1 + max_raw]u8 = undefined;
        data[0] = 0;
        std.mem.writeInt(u32, data[1..5], @intCast(self.len), .little);
        var pos: usize = 5;
        for (self.items[0..self.len]) |item| switch (item) {
            .boolean => |v| {
                data[pos] = 1;
                data[pos + 1] = @intFromBool(v);
                pos += 2;
            },
            .integer => |x| {
                const bits: u128 = @bitCast(if (x < 0) ~x else x);
                const n = (128 - @clz(bits)) / 8 + 1;
                data[pos] = 0;
                data[pos + 1] = 10;
                std.mem.writeInt(u32, data[pos + 2 ..][0..4], n, .little);
                std.mem.writeInt(i128, data[pos + 6 ..][0..16], x, .little);
                pos += 6 + n;
            },
        };
        // The fixed-block compressor covers scalar and pair failure blobs.
        if (pos <= 49) {
            var tmp: [80]u8 = undefined;
            const compressed = pack(data[1..pos], &tmp);
            if (compressed.len < pos - 1) {
                data[0] = 1;
                pos = 1 + compressed.len;
                @memcpy(data[1..pos], compressed);
            }
        }
        return codec.Encoder.encode(output, data[0..pos]);
    }
};

pub fn encode(x: i128, output: *[40]u8) []const u8 {
    var records = Records{};
    records.append(.{ .integer = x });
    return records.encode(output);
}

pub fn decode(input: []const u8) !i128 {
    const records = try read(input);
    if (records.len != 1 or records.items[0] != .integer) return error.BadTape;
    return records.items[0].integer;
}

pub fn read(input: []const u8) !Records {
    var buf: [max_raw + 128]u8 = undefined;
    const len = try codec.Decoder.calcSizeForSlice(input);
    if (len < 2 or len > buf.len) return error.BadTape;
    try codec.Decoder.decode(buf[0..len], input);
    var raw: [max_raw]u8 = undefined;
    var data: []const u8 = buf[1..len];
    if (buf[0] == 1) {
        var stream = std.io.fixedBufferStream(data);
        var out = std.io.fixedBufferStream(&raw);
        try std.compress.zlib.decompress(stream.reader(), out.writer());
        data = out.getWritten();
    } else if (buf[0] != 0) return error.BadTape;
    if (data.len < 4) return error.BadTape;
    const count = std.mem.readInt(u32, data[0..4], .little);
    if (count > capacity) return error.BadTape;
    data = data[4..];
    var records = Records{};
    for (0..count) |_| {
        if (data.len < 2) return error.BadTape;
        const kind = data[0];
        const sub = data[1];
        data = data[2..];
        if (kind == 1) {
            records.append(.{ .boolean = sub != 0 });
            continue;
        }
        if (kind != 0 or sub > 10) return error.BadTape;
        const n: usize = if (sub == 10) blk: {
            if (data.len < 4) return error.BadTape;
            const size = std.mem.readInt(u32, data[0..4], .little);
            data = data[4..];
            break :blk size;
        } else @as(usize, 1) << @intCast(sub % 5);
        if (n > data.len or n > 16) return error.BadTape;
        const unsigned = sub >= 5 and sub <= 9;
        if (unsigned and n == 16 and data[15] >= 128) return error.Unsupported;
        var b: [16]u8 = undefined;
        @memset(&b, if (!unsigned and n != 0 and data[n - 1] >= 128) 255 else 0);
        @memcpy(b[0..n], data[0..n]);
        records.append(.{ .integer = std.mem.readInt(i128, &b, .little) });
        data = data[n..];
    }
    return records;
}

// RFC 1951 fixed-code block. At most 48 input bytes across two integer records.
// Match search and one-step lookahead follow miniz_oxide (LICENSE.miniz).
const Bits = struct {
    bytes: [80]u8 = [_]u8{0} ** 80,
    pos: usize = 0,
    fn push(self: *Bits, value: usize, width: usize, msb: bool) void {
        for (0..width) |i| {
            const shift = if (msb) width - i - 1 else i;
            const bit: u8 = @intCast((value >> @intCast(shift)) & 1);
            self.bytes[self.pos / 8] |= bit << @intCast(self.pos % 8);
            self.pos += 1;
        }
    }
    fn literal(self: *Bits, v: usize) void {
        if (v < 144) self.push(48 + v, 8, true) else if (v < 256) self.push(400 + v - 144, 9, true) else self.push(v - 256, 7, true);
    }
};
const Match = struct { length: usize = 2, distance: usize = 0 };
fn longest(data: []const u8, i: usize) Match {
    var m = Match{};
    var j = i;
    while (j > 1) {
        j -= 1;
        var n: usize = 0;
        while (i + n < data.len and data[j + n] == data[i + n]) n += 1;
        if (n > m.length) m = .{ .length = n, .distance = i - j };
    }
    return m;
}
fn slot(bases: []const usize, n: usize) usize {
    var i: usize = 0;
    while (i + 1 < bases.len and bases[i + 1] <= n) i += 1;
    return i;
}
fn pack(data: []const u8, out: *[80]u8) []const u8 {
    const lengths = [_]usize{ 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43 };
    const distances = [_]usize{ 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33 };
    var bits = Bits{};
    bits.push(3, 3, false);
    var i: usize = 0;
    while (i < data.len) {
        const m = longest(data, i);
        if (m.distance == 0 or longest(data, i + 1).length > m.length) {
            bits.literal(data[i]);
            i += 1;
        } else {
            const l = slot(&lengths, m.length);
            const d = slot(&distances, m.distance);
            bits.literal(257 + l);
            bits.push(m.length - lengths[l], l / 4 -| 1, false);
            bits.push(d, 5, true);
            bits.push(m.distance - distances[d], d / 2 -| 1, false);
            i += m.length;
        }
    }
    bits.literal(256);
    const n = (bits.pos + 7) / 8;
    out[0] = 120;
    out[1] = 156;
    @memcpy(out[2 .. 2 + n], bits.bytes[0..n]);
    std.mem.writeInt(u32, out[2 + n ..][0..4], std.hash.Adler32.hash(data), .big);
    return out[0 .. n + 6];
}
