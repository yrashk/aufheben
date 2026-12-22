// Scalar version-1 replay records, little-endian two's complement.
const std = @import("std");
const codec = std.base64.standard;
pub fn encode(x: i128, output: *[40]u8) []const u8 {
    var data = [_]u8{0} ** 27;
    const bits: u128 = @bitCast(if (x < 0) ~x else x);
    const n = (128 - @clz(bits)) / 8 + 1;
    data[1] = 1;
    data[6] = 10;
    data[7] = n;
    std.mem.writeInt(i128, data[11..27], x, .little);
    var tmp: [48]u8 = undefined;
    const packed_data = pack(data[1 .. 11 + n], &tmp);
    if (packed_data.len < 10 + n) {
        data[0] = 1;
        @memcpy(data[1 .. 1 + packed_data.len], packed_data);
        return codec.Encoder.encode(output, data[0 .. 1 + packed_data.len]);
    }
    return codec.Encoder.encode(output, data[0 .. 11 + n]);
}

pub fn decode(input: []const u8) !i128 {
    var buf: [128]u8 = undefined;
    const len = try codec.Decoder.calcSizeForSlice(input);
    if (len < 2 or len > buf.len) return error.BadTape;
    try codec.Decoder.decode(buf[0..len], input);
    var raw: [26]u8 = undefined;
    var data: []const u8 = buf[1..len];
    if (buf[0] == 1) {
        var stream = std.io.fixedBufferStream(data);
        var out = std.io.fixedBufferStream(&raw);
        try std.compress.zlib.decompress(stream.reader(), out.writer());
        data = out.getWritten();
    } else if (buf[0] != 0) return error.BadTape;
    if (data.len < 11 or data.len > 26 or !std.mem.eql(u8, data[0..6], &.{ 1, 0, 0, 0, 0, 10 }) or std.mem.readInt(u32, data[6..10], .little) != data.len - 10) return error.BadTape;
    var b: [16]u8 = undefined;
    @memset(&b, if (data[data.len - 1] >= 128) 255 else 0);
    @memcpy(b[0 .. data.len - 10], data[10..]);
    return std.mem.readInt(i128, &b, .little);
}

// RFC 1951 fixed-code block. At most 26 input bytes in a scalar record.
// Match search and one-step lookahead follow miniz_oxide (LICENSE.miniz).
const Bits = struct {
    bytes: [48]u8 = [_]u8{0} ** 48,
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
fn pack(data: []const u8, out: *[48]u8) []const u8 {
    const lengths = [_]usize{ 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23 };
    const distances = [_]usize{ 1, 2, 3, 4, 5, 7, 9, 13, 17, 25 };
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
