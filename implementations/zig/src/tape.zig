// Version-1 integer and Boolean records. Integers use little-endian two's complement.
const std = @import("std");
const codec = std.base64.standard;
pub const Choice = union(enum) { integer: i128, boolean: bool };
pub const capacity = 1025; // Includes abandoned recursive attempts and retry markers
const max_raw = 4 + capacity * 22;
const wideBytes = @bitSizeOf(i1096) / 8;
const max_block = 8192;
const compressed_capacity = max_block + 8;
pub const WideBuffer = [codec.Encoder.calcSize(11 + wideBytes)]u8;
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
        return finish(&data, pos, output);
    }
};

pub fn finish(data: []u8, end: usize, output: []u8) []const u8 {
    var pos = end;
    // Short bodies use a single block. Keep the raw form unless it is smaller compressed.
    if (pos <= max_block + 1) {
        var tmp: [compressed_capacity]u8 = undefined;
        const compressed = pack(data[1..pos], &tmp);
        if (compressed.len < pos - 1) {
            data[0] = 1;
            pos = 1 + compressed.len;
            @memcpy(data[1..pos], compressed);
        }
    }
    return codec.Encoder.encode(output, data[0..pos]);
}

pub fn putWide(data: []u8, x: i1096) usize {
    data[0..2].* = .{ 0, 10 };
    const bits: u1096 = @bitCast(if (x < 0) ~x else x);
    const n = (1096 - @clz(bits)) / 8 + 1;
    std.mem.writeInt(u32, data[2..6], n, .little);
    std.mem.writeInt(i1096, data[6..][0..wideBytes], x, .little);
    return 6 + n;
}

pub fn encodeWide(x: i1096, output: *WideBuffer) []const u8 {
    var data: [11 + wideBytes]u8 = undefined;
    data[0..5].* = .{ 0, 1, 0, 0, 0 };
    const n = putWide(data[5..], x);
    return finish(&data, 5 + n, output);
}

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

const Big = std.math.big.int.Managed;

// A single request owns the decode buffers and the returned limbs.
// Bound inflated input by the worker's 1 MiB request limit.
pub fn decodeBig(arena: std.mem.Allocator, blob: []const u8) !Big {
    const limit = 1024 * 1024;
    const n = try codec.Decoder.calcSizeForSlice(blob);
    if (n < 2 or n > limit + 1) return error.BadTape;
    const buf = try arena.alloc(u8, n);
    try codec.Decoder.decode(buf, blob);
    const raw = if (buf[0] == 1) try arena.alloc(u8, limit) else buf[0..0];
    var data = try unpackEnvelope(buf, raw);
    const count = try length(&data);
    if (count == 0 or (try take(&data, 1))[0] != 0) return error.BadTape;
    const sub = (try take(&data, 1))[0];
    const bytes = try take(&data, try integerSize(&data, sub));
    try validateSuffix(&data, count - 1, 0);
    const bits = 8 * bytes.len;
    var result = try Big.initCapacity(arena, std.math.big.int.calcTwosCompLimbCount(bits));
    var x = result.toMutable();
    x.readTwosComplement(bytes, bits, .little, if (sub >= 5 and sub <= 9) .unsigned else .signed);
    result.setMetadata(x.positive, x.len);
    return result;
}

pub fn encodeBig(arena: std.mem.Allocator, x: Big) ![]const u8 {
    const bits = x.toConst().bitCountTwosCompForSignedness(.signed);
    const n = @max(1, (bits + 7) / 8);
    const data = try arena.alloc(u8, 11 + n);
    @memcpy(data[0..7], &[_]u8{ 0, 1, 0, 0, 0, 0, 10 });
    std.mem.writeInt(u32, data[7..11], std.math.cast(u32, n) orelse return error.BadTape, .little);
    x.toConst().writeTwosComplement(data[11..], .little);
    const output = try arena.alloc(u8, codec.Encoder.calcSize(data.len));
    return finish(data, data.len, output);
}
pub fn decodeWide(input: []const u8) !i1096 {
    var value: i1096 = undefined;
    _ = try readImpl(input, &value);
    return value;
}
pub fn read(input: []const u8) !Records {
    return readImpl(input, null);
}
pub fn take(data: *[]const u8, n: usize) ![]const u8 {
    if (n > data.len) return error.BadTape;
    const bytes = data.*[0..n];
    data.* = data.*[n..];
    return bytes;
}
pub fn length(data: *[]const u8) !usize {
    return std.mem.readInt(u32, (try take(data, 4))[0..4], .little);
}
fn integerSize(data: *[]const u8, sub: u8) !usize {
    if (sub > 10) return error.BadTape;
    if (sub == 10) return length(data);
    return @as(usize, 1) << @intCast(sub % 5);
}

// A scalar reads only its first choice, but the entire declared record
// list must be well formed. Bytes after that list are outside the tape.
pub fn validateSuffix(data: *[]const u8, count: usize, depth: usize) error{BadTape}!void {
    if (depth > 100) return error.BadTape;
    for (0..count) |_| {
        const tag = (try take(data, 1))[0];
        switch (tag) {
            0 => {
                const sub = (try take(data, 1))[0];
                _ = try take(data, try integerSize(data, sub));
            },
            1 => _ = try take(data, 1),
            2 => _ = try take(data, 8),
            3 => _ = try take(data, try length(data)),
            4 => {
                const n = try length(data);
                // Only the typed text draw interprets these words as Unicode.
                if (n > data.len / 4) return error.BadTape;
                _ = try take(data, n * 4);
            },
            5 => try validateSuffix(data, try length(data), depth + 1),
            else => return error.BadTape,
        }
    }
}

pub fn envelope(input: []const u8, buf: []u8, raw: []u8) ![]const u8 {
    const len = try codec.Decoder.calcSizeForSlice(input);
    if (len < 2 or len > buf.len) return error.BadTape;
    try codec.Decoder.decode(buf[0..len], input);
    return unpackEnvelope(buf[0..len], raw);
}

fn unpackEnvelope(buf: []const u8, raw: []u8) ![]const u8 {
    var data: []const u8 = buf[1..];
    if (buf[0] == 1) {
        var stream = std.io.fixedBufferStream(data);
        var out = std.io.fixedBufferStream(raw);
        try std.compress.zlib.decompress(stream.reader(), out.writer());
        data = out.getWritten();
    } else if (buf[0] != 0) return error.BadTape;
    if (data.len < 4) return error.BadTape;
    return data;
}

// A float tape stores the original binary64 bits even for a binary32 draw.
pub fn readFloat(input: []const u8) !f64 {
    var buf: [max_raw + 128]u8 = undefined;
    var raw: [max_raw]u8 = undefined;
    var data = try envelope(input, &buf, &raw);
    const count = try length(&data);
    if (count == 0 or (try take(&data, 1))[0] != 2) return error.BadTape;
    const bits = std.mem.readInt(u64, (try take(&data, 8))[0..8], .little);
    try validateSuffix(&data, count - 1, 0);
    return @bitCast(bits);
}

pub fn encodeFloat(x: f64, output: *[40]u8) []const u8 {
    var data: [14]u8 = undefined;
    data[0..6].* = .{ 0, 1, 0, 0, 0, 2 };
    std.mem.writeInt(u64, data[6..], @bitCast(x), .little);
    return finish(&data, data.len, output);
}

// A sized draw consumes one typed record, unless the alphabet is empty.
pub const SizedReplay = struct { value: []const u8, blob: []const u8 };
pub fn readSized(a: std.mem.Allocator, input: []const u8, binary: bool, empty: bool, low: usize, high: usize) !SizedReplay {
    var buf: [max_raw + 128]u8 = undefined;
    var raw: [max_raw]u8 = undefined;
    const body = try envelope(input, &buf, &raw);
    var data = body;
    const count = try length(&data);
    const used: usize = @intFromBool(!empty);
    if (count < used or count > capacity) return error.BadTape;
    var value: []const u8 = "";
    if (!empty) {
        const expected: u8 = if (binary) 3 else 4;
        if ((try take(&data, 1))[0] != expected) return error.BadTape;
        const n = try length(&data);
        if (n < low or n > high) return error.InvalidReplay;
        if (binary) {
            value = try a.dupe(u8, try take(&data, n));
        } else {
            const text = try a.alloc(u8, 4 * n);
            var pos: usize = 0;
            for (0..n) |_| {
                const cp = try length(&data);
                if (cp > 0x10ffff or (cp >= 0xd800 and cp <= 0xdfff)) return error.BadTape;
                pos += try std.unicode.utf8Encode(@intCast(cp), text[pos..]);
            }
            value = text[0..pos];
        }
    }
    const end = body.len - data.len;
    try validateSuffix(&data, count - used, 0);
    const consumed = try a.alloc(u8, end + 1);
    consumed[0] = 0;
    std.mem.writeInt(u32, consumed[1..5], @intCast(used), .little);
    @memcpy(consumed[5..], body[4..end]);
    const output = try a.alloc(u8, codec.Encoder.calcSize(consumed.len));
    return .{ .value = value, .blob = codec.Encoder.encode(output, consumed) };
}

pub fn readMagnitude(data: *[]const u8, sub: u8) !i1096 {
    const n = try integerSize(data, sub);
    if (n > wideBytes) return error.Unsupported;
    const value = try take(data, n);
    const unsigned = sub >= 5 and sub <= 9;
    var bytes: [wideBytes]u8 = @splat(if (!unsigned and n != 0 and value[n - 1] >= 128) 255 else 0);
    @memcpy(bytes[0..n], value);
    return std.mem.readInt(i1096, &bytes, .little);
}

fn readImpl(input: []const u8, wide: ?*i1096) !Records {
    var buf: [max_raw + 128]u8 = undefined;
    var raw: [max_raw]u8 = undefined;
    var data = try envelope(input, &buf, &raw);
    const count = std.mem.readInt(u32, data[0..4], .little);
    if (count > capacity) return error.BadTape;
    data = data[4..];
    var records = Records{};
    if (wide != null and count == 0) return error.BadTape;
    for (0..count) |_| {
        if (data.len < 2) return error.BadTape;
        const kind = data[0];
        const sub = data[1];
        data = data[2..];
        if (kind == 1 and wide == null) {
            records.append(.{ .boolean = sub != 0 });
            continue;
        }
        if (kind != 0) return error.BadTape;
        if (wide) |value| {
            value.* = try readMagnitude(&data, sub);
            try validateSuffix(&data, count - 1, 0);
            return records;
        }
        const n = try integerSize(&data, sub);
        if (n > data.len) return error.BadTape;
        const unsigned = sub >= 5 and sub <= 9;
        if (n > 16) return error.BadTape;
        if (unsigned and n == 16 and data[15] >= 128) return error.Unsupported;
        var b: [16]u8 = undefined;
        @memset(&b, if (!unsigned and n != 0 and data[n - 1] >= 128) 255 else 0);
        @memcpy(b[0..n], data[0..n]);
        records.append(.{ .integer = std.mem.readInt(i128, &b, .little) });
        data = data[n..];
    }
    return records;
}

// RFC 1951 single-block encoder for short tapes including nested integers.
// Match search and one-step lookahead follow miniz_oxide (LICENSE.miniz).
const Bits = struct {
    bytes: [max_block + 2]u8 = @splat(0),
    pos: usize = 0,
    fn push(self: *Bits, value: usize, width: usize, msb: bool) void {
        if (self.pos >= max_block * 8) return; // Already longer than any supported body.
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
// The level-six match search groups three links into one probe. Finding
// the target suffix ends that group, even if the leading bytes then differ.
fn longest(data: []const u8, prior: []const u16, i: usize, initial: usize) Match {
    var m = Match{ .length = initial };
    var j = i;
    const limit = @min(258, data.len - i);
    const budget: usize = if (initial < 32) 43 else 11;
    for (0..budget) |_| {
        if (m.length >= limit) break;
        for (0..3) |_| {
            j = prior[j];
            if (j == 0) return m;
            if (data[i + m.length - 1] != data[j + m.length - 1] or data[i + m.length] != data[j + m.length]) continue;
            var n: usize = 0;
            while (n < limit and data[j + n] == data[i + n]) n += 1;
            if (n > m.length) m = .{ .length = n, .distance = i - j };
            break;
        }
    }
    return m;
}
fn slot(bases: []const usize, n: usize) usize {
    var i: usize = 0;
    while (i + 1 < bases.len and bases[i + 1] <= n) i += 1;
    return i;
}

// Build canonical codes with ties broken by symbol, then merge order.
// Internal node numbers follow the leaves, so depths can be read backwards.
const Book = struct {
    widths: [288]u8 = @splat(0),
    codes: [288]u16 = @splat(0),
    n: usize,

    fn less(freq: []const u16, a: usize, b: usize) bool {
        return if (freq[a] == freq[b]) a < b else freq[a] < freq[b];
    }

    fn limitWidths(book: *Book, freq: []const u16, limit: u8) void {
        // Clamp the depths, then split shorter codes to free excess slots
        // at the deepest level, preserving the number of symbols.
        var histogram: [16]usize = @splat(0);
        var symbols: [288]usize = undefined;
        var count: usize = 0;
        var slots: usize = 0;
        for (book.widths[0..book.n], 0..) |w, i| {
            if (w == 0) continue;
            const depth = @min(w, limit);
            histogram[depth] += 1;
            slots += @as(usize, 1) << @intCast(limit - depth);
            symbols[count] = i;
            count += 1;
        }
        while (slots > @as(usize, 1) << @intCast(limit)) : (slots -= 1) {
            var w = limit - 1;
            while (histogram[w] == 0) w -= 1;
            histogram[limit] -= 1;
            histogram[w] -= 1;
            histogram[w + 1] += 2;
        }
        std.mem.sort(usize, symbols[0..count], freq, less);
        for (histogram, 0..) |amount, w| {
            for (0..amount) |_| {
                count -= 1;
                book.widths[symbols[count]] = @intCast(w);
            }
        }
    }

    fn build(frequencies: []const u16, minimum: usize, limit: u8) Book {
        var book = Book{ .n = minimum };
        var weights: [576]u16 = @splat(0);
        @memcpy(weights[0..frequencies.len], frequencies);
        var parents: [576]usize = @splat(0);
        var n = frequencies.len;
        while (true) {
            var first = n;
            var second = n;
            for (weights[0..n], 0..) |w, i| {
                if (w == 0) continue;
                if (first == n or w < weights[first]) {
                    second = first;
                    first = i;
                } else if (second == n or w < weights[second]) second = i;
            }
            if (second == n) break;
            weights[n] = weights[first] + weights[second];
            weights[first] = 0;
            weights[second] = 0;
            parents[first] = n;
            parents[second] = n;
            n += 1;
        }
        var depth: [576]u8 = @splat(0);
        while (n > 0) {
            n -= 1;
            if (parents[n] != 0) depth[n] = depth[parents[n]] + 1;
            if (n < frequencies.len and frequencies[n] != 0) {
                book.n = @max(book.n, n + 1);
                book.widths[n] = @max(1, depth[n]);
            }
        }
        if (std.mem.max(u8, book.widths[0..book.n]) > limit) book.limitWidths(frequencies, limit);
        var code: u16 = 0;
        for (1..16) |width| {
            code <<= 1;
            for (book.widths[0..book.n], 0..) |w, i| {
                if (w == width) {
                    book.codes[i] = code;
                    code += 1;
                }
            }
        }
        return book;
    }
    fn emit(book: *const Book, bits: *Bits, sym: usize) void {
        bits.push(book.codes[sym], book.widths[sym], true);
    }
};

fn dynamicHeader(bits: *Bits, lit: *const Book, dist: *const Book) void {
    const order = [_]usize{ 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 };
    var sizes: [320]u8 = undefined;
    @memcpy(sizes[0..lit.n], lit.widths[0..lit.n]);
    @memcpy(sizes[lit.n .. lit.n + dist.n], dist.widths[0..dist.n]);
    const Run = struct { sym: usize, extra: usize = 0, width: usize = 0 };
    var runs: [320]Run = undefined;
    var count: usize = 0;
    var frequencies: [19]u16 = @splat(0);
    var i: usize = 0;
    while (i < lit.n + dist.n) {
        const w = sizes[i];
        std.debug.assert(w <= 15);
        var end = i + 1;
        while (end < lit.n + dist.n and sizes[end] == w) : (end += 1) {}
        if (w != 0) {
            runs[count] = .{ .sym = w };
            count += 1;
            i += 1;
        }
        while (i < end) : (count += 1) {
            const remaining = end - i;
            if (remaining < 3) {
                runs[count] = .{ .sym = w };
                i += 1;
            } else if (w != 0) {
                const k = @min(6, remaining);
                runs[count] = .{ .sym = 16, .extra = k - 3, .width = 2 };
                i += k;
            } else if (remaining <= 10) {
                runs[count] = .{ .sym = 17, .extra = remaining - 3, .width = 3 };
                i = end;
            } else {
                const k = @min(138, remaining);
                runs[count] = .{ .sym = 18, .extra = k - 11, .width = 7 };
                i += k;
            }
        }
    }
    for (runs[0..count]) |run| frequencies[run.sym] += 1;
    const book = Book.build(&frequencies, 19, 7);
    var n: usize = order.len;
    while (n > 4 and book.widths[order[n - 1]] == 0) n -= 1;
    bits.push(5, 3, false);
    bits.push(lit.n - 257, 5, false);
    bits.push(dist.n - 1, 5, false);
    bits.push(n - 4, 4, false);
    for (order[0..n]) |sym| bits.push(book.widths[sym], 3, false);
    for (runs[0..count]) |run| {
        book.emit(bits, run.sym);
        bits.push(run.extra, run.width, false);
    }
}

fn pack(data: []const u8, out: *[compressed_capacity]u8) []const u8 {
    const lengths = [_]usize{ 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258 };
    const distances = [_]usize{ 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145 };
    const Token = struct { symbol: usize, m: Match = .{} };
    var tokens: [max_block + 1]Token = undefined;
    var literals: [286]u16 = @splat(0);
    var offsets: [distances.len]u16 = @splat(0);
    var prior: [max_block]u16 = @splat(0);
    var heads: [32768]u16 = @splat(0);
    var j: usize = 1;
    while (j + 2 < data.len) : (j += 1) {
        const key = ((@as(usize, data[j]) << 10) ^ (@as(usize, data[j + 1]) << 5) ^ data[j + 2]) & 32767;
        prior[j] = heads[key];
        heads[key] = @intCast(j);
    }
    var count: usize = 0;
    var i: usize = 0;
    while (i < data.len) : (count += 1) {
        var m = longest(data, &prior, i, 2);
        while (m.distance != 0 and m.length < 128) {
            const longer = longest(data, &prior, i + 1, m.length);
            if (longer.distance == 0) break;
            tokens[count] = .{ .symbol = data[i] };
            literals[data[i]] += 1;
            count += 1;
            i += 1;
            m = longer;
        }
        if (m.distance == 0) {
            tokens[count] = .{ .symbol = data[i] };
            i += 1;
        } else {
            tokens[count] = .{ .symbol = 257 + slot(&lengths, m.length), .m = m };
            offsets[slot(&distances, m.distance)] += 1;
            i += m.length;
        }
        literals[tokens[count].symbol] += 1;
    }
    tokens[count] = .{ .symbol = 256 };
    literals[256] = 1;
    var bits = Bits{};
    const dynamic = data.len >= 48;
    var lit: Book = undefined;
    var dist: Book = undefined;
    if (dynamic) {
        lit = Book.build(&literals, 257, 15);
        dist = Book.build(&offsets, 1, 15);
        dynamicHeader(&bits, &lit, &dist);
    } else bits.push(3, 3, false);
    for (tokens[0 .. count + 1]) |tok| {
        if (dynamic) lit.emit(&bits, tok.symbol) else bits.literal(tok.symbol);
        if (tok.m.distance == 0) continue;
        const l = tok.symbol - 257;
        const d = slot(&distances, tok.m.distance);
        bits.push(tok.m.length - lengths[l], if (l == 28) 0 else l / 4 -| 1, false);
        if (dynamic) dist.emit(&bits, d) else bits.push(d, 5, true);
        bits.push(tok.m.distance - distances[d], d / 2 -| 1, false);
    }
    const n = (bits.pos + 7) / 8;
    out[0] = 120;
    out[1] = 156;
    @memcpy(out[2 .. 2 + n], bits.bytes[0..n]);
    std.mem.writeInt(u32, out[2 + n ..][0..4], std.hash.Adler32.hash(data), .big);
    return out[0 .. n + 6];
}

test "scalar prefix validates nested records but ignores undeclared bytes" {
    const prefix = [_]u8{ 0, 2, 0, 0, 0, 0, 0, 42 };
    const nested = [_]u8{ 5, 2, 0, 0, 0, 1, 1, 0, 10, 1, 0, 0, 0, 7 };
    var buf: [100]u8 = undefined;
    try std.testing.expectEqual(42, try decodeWide(codec.Encoder.encode(&buf, &(prefix ++ nested ++ .{255}))));
    try std.testing.expectError(error.BadTape, decodeWide(codec.Encoder.encode(&buf, &(prefix ++ nested[0 .. nested.len - 1].*))));
    try std.testing.expectError(error.BadTape, decodeWide(codec.Encoder.encode(&buf, &(prefix ++ .{ 255, 1 }))));
    try std.testing.expectEqual(42, try decodeWide(codec.Encoder.encode(&buf, &(prefix ++ .{ 4, 1, 0, 0, 0, 0, 216, 0, 0 }))));
    try std.testing.expectError(error.BadTape, decodeWide(codec.Encoder.encode(&buf, &(prefix ++ .{ 4, 1, 0, 0, 0, 0, 216, 0 }))));
}

// Split a heterogeneous tape into individual typed choices. Keep the original
// wire bytes for a consumed prefix, normalizing nonzero Boolean encodings.
pub const Fields = struct {
    items: [][]const u8,
    prefix: []const u8,

    pub fn readPrefix(a: std.mem.Allocator, input: []const u8, used: usize) !Fields {
        var buf: [max_raw + 128]u8 = undefined;
        var raw: [max_raw]u8 = undefined;
        const body = try envelope(input, &buf, &raw);
        var data = body;
        const count = try length(&data);
        if (count > capacity or used > count) return error.BadTape;
        const fields = try a.alloc([]const u8, used);
        const out = try a.alloc(u8, body.len + 1);
        out[0] = 0;
        std.mem.writeInt(u32, out[1..5], @intCast(used), .little);
        var pos: usize = 5;
        for (fields) |*field| {
            const before = data;
            try validateSuffix(&data, 1, 0);
            const size = before.len - data.len;
            @memcpy(out[pos..][0..size], before[0..size]);
            if (before[0] == 1 and before[1] != 0) out[pos + 1] = 1;
            const single = try a.alloc(u8, size + 5);
            single[0..5].* = .{ 0, 1, 0, 0, 0 };
            @memcpy(single[5..], out[pos..][0..size]);
            field.* = codec.Encoder.encode(try a.alloc(u8, codec.Encoder.calcSize(single.len)), single);
            pos += size;
        }
        try validateSuffix(&data, count - used, 0);
        return .{ .items = fields, .prefix = codec.Encoder.encode(try a.alloc(u8, codec.Encoder.calcSize(pos)), out[0..pos]) };
    }
};

test "typed prefixes canonicalize Boolean bytes and preserve signed zero" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const bytes = [_]u8{ 0, 2, 0, 0, 0, 1, 255, 2, 0, 0, 0, 0, 0, 0, 0, 128 };
    var buf: [32]u8 = undefined;
    const blob = codec.Encoder.encode(&buf, &bytes);
    const pair = try Fields.readPrefix(a, blob, 2);
    try std.testing.expectEqual(@as(u64, 1 << 63), @as(u64, @bitCast(try readFloat(pair.items[1]))));
    const prefix = try Fields.readPrefix(a, blob, 1);
    try std.testing.expectEqualStrings("AAEAAAABAQ==", prefix.prefix);
    try std.testing.expectError(error.BadTape, Fields.readPrefix(a, blob, 3));
}

test "seven-bit header limit on a reduced signed list from seed 713414" {
    const values = [_]i128{ -63, -1811, 6103, 428, 28664, -128, -2603, -2218, 32766, 417, -6769, 2983, -8, 12456, 27038, -2876, -371, 6469, 2019, -407, -29, -20379, -24741, 335, -981, -32768, 20419, -571, 17403, 8989, -3263 };
    var records = Records{};
    for (values) |x| records.append(.{ .integer = x });
    var output: Buffer = undefined;
    try std.testing.expectEqualStrings("AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQBydVBTUH/7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhTW4MrOhamLf4FPg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw=", records.encode(&output));
}

test "single block with a 4050-byte backwards distance" {
    // A 4086-byte signed integer with the same eleven bytes in two places.
    var data: [4097]u8 = @splat(0);
    @memcpy(data[1..11], "\x01\x00\x00\x00\x00\x0a\xf6\x0f\x00\x00");
    @memcpy(data[11..22], "ABCDEFGHIJK");
    @memcpy(data[4061..4072], "ABCDEFGHIJK");
    data[4096] = 1;
    var output: Buffer = undefined;
    try std.testing.expectEqualStrings("AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW", finish(&data, data.len, &output));
}
