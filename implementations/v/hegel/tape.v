module hegel

import encoding.base64
import encoding.binary
import compress.zlib
import compress.deflate
import hash.adler32
import math.bits
import math.big

const max_tape_bytes = 65536

pub fn encode(nodes []Choice) !string {
	mut raw := []u8{len: 4}
	binary.little_endian_put_u32(mut raw, u32(nodes.len))
	for n in nodes {
		if u := n.unsigned {
			bounds := WideIntegers{ low: big.integer_from_u64(u.low), high: big.integer_from_u64(u.high) }
			bounds.write_integer(mut raw, big.integer_from_u64(u.value))!
		} else if n.flag {
			raw << [u8(1), u8(n.value)]
		} else {
			x := u64(n.value)
			size := bits.len_64(if n.value < 0 { ~x } else { x }) / 8 + 1
			raw << [u8(0), 10, u8(size), 0, 0, 0]
			for i in 0 .. size { raw << u8(x >> (8 * i)) }
		}
	}
	return encode_envelope(raw)
}

fn encode_envelope(raw []u8) !string {
	mut envelope := [u8(0)]
	if raw.len > 11 {
		packed := short_deflate(raw) or { zlib.compress(raw)! }
		if packed.len < raw.len {
			envelope[0] = 1
			envelope << packed
			return base64.encode(envelope)
		}
	}
	envelope << raw
	return base64.encode(envelope)
}

fn payload(blob string) ![]u8 {
	// Allow a raw envelope tag and base64 padding around the full tape.
	if blob.len > 4 * ((max_tape_bytes + 3) / 3) || blob.len % 4 != 0 { return error('invalid base64') }
	envelope := base64.decode(blob)
	if envelope.len < 2 || envelope[0] > 1 || base64.encode(envelope) != blob {
		return error('invalid envelope')
	}
	data := if envelope[0] == 1 { first_stream(envelope[1..])! } else { envelope[1..].clone() }
	if data.len < 4 || data.len > max_tape_bytes { return error('invalid payload') }
	return data
}

// Validate all declared records, even those the scalar property will not draw.
// A V1 clone contains a nested count, without a byte length.
fn record_end(data []u8, start int, depth int) !int {
	if start >= data.len { return error('missing choice') }
	tag := data[start]
	mut pos := start + 1
	mut n := u32(0)
	if tag == 0 {
		if pos >= data.len || data[pos] > 10 { return error('invalid integer tag') }
		sub := data[pos]
		pos++
		if sub < 10 { n = u32(1) << (sub % 5) }
	} else if tag == 1 {
		n = 1
	} else if tag == 2 {
		n = 8
	} else if tag > 5 {
		return error('unknown choice')
	}
	if n == 0 {
		if pos + 4 > data.len { return error('truncated length') }
		n = binary.little_endian_u32(data[pos..])
		pos += 4
	}
	if n > u32(data.len - pos) { return error('truncated record') }
	if tag == 5 {
		if depth >= 100 { return error('clone depth') }
		for _ in 0 .. int(n) { pos = record_end(data, pos, depth + 1)! }
		return pos
	}
	if tag == 4 {
		if n > u32((data.len - pos) / 4) { return error('truncated text') }
		// Unused text stores opaque u32s. Check Unicode at the actual draw.
		return pos + 4 * int(n)
	}
	return pos + int(n)
}

fn single_payload(blob string) ![]u8 {
	data := payload(blob)!
	count := binary.little_endian_u32(data)
	if count == 0 { return data[..4].clone() }
	if count > u32((data.len - 4) / 2) { return error('invalid choice count') }
	end := record_end(data, 4, 0)!
	mut pos := end
	for _ in 1 .. int(count) { pos = record_end(data, pos, 0)! }
	mut first := data[..end].clone()
	binary.little_endian_put_u32(mut first, 1)
	return first
}

pub fn decode(blob string) ![]Choice {
	return decode_choices(payload(blob)!)
}

// Read only the choices the callback needs. The remaining records
// still have to be structurally complete, even if they use other tags.
struct TapeReader {
	data []u8
mut:
	pos int = 4
	left int
}

fn reader(data []u8) !TapeReader {
	count := binary.little_endian_u32(data)
	if count > u32((data.len - 4) / 2) { return error('invalid choice count') }
	return TapeReader{ data: data, left: int(count) }
}

fn (r TapeReader) finish() ! {
	mut pos := r.pos
	for _ in 0 .. r.left { pos = record_end(r.data, pos, 0)! }
}

fn (mut r TapeReader) next() !Choice {
	if r.left == 0 { return error('exhausted tape') }
	r.left--
	data := r.data
	mut pos := r.pos
	if pos + 2 > data.len { return error('missing tag') }
	tag, sub := data[pos], data[pos + 1]
	pos += 2
	if tag == 1 {
		r.pos = pos
		return Choice{ flag: true, value: i64(sub != 0) }
	}
	if tag != 0 || sub > 10 { return error('unsupported tag') }
	mut size := u32(1) << (sub % 5)
	if sub == 10 {
		if pos + 4 > data.len { return error('missing length') }
		size = binary.little_endian_u32(data[pos..])
		pos += 4
	}
	if size > u32(data.len - pos) { return error('invalid integer') }
	signed := sub < 5 || sub == 10
	mut x := if size > 0 && signed && data[pos + int(size) - 1] >= 128 {
		max_u64
	} else {
		u64(0)
	}
	// Wider encodings are valid only when the discarded high bytes
	// are a genuine sign or zero extension of the low 64 bits.
	for i := int(size) - 1; i >= 8; i-- {
		if data[pos + i] != u8(x) { return error('integer overflow') }
	}
	if size > 8 && signed && (data[pos + 7] >= 128) != (x != 0) {
		return error('integer sign overflow')
	}
	width := if size > 8 { 8 } else { int(size) }
	for i := width - 1; i >= 0; i-- {
		x = (x << 8) | u64(data[pos + i])
	}
	if !signed && i64(x) < 0 { return error('unsigned overflow') }
	r.pos = pos + int(size)
	return Choice{ value: i64(x) }
}

fn decode_choices(data []u8) ![]Choice {
	mut r := reader(data)!
	if r.left > 1024 { return error('too many choices') }
	mut nodes := []Choice{}
	for r.left > 0 { nodes << r.next()! }
	return nodes
}

// The checksum follows the first DEFLATE block sequence, even if another
// stream follows it. Bound inflation before allocating the entire tape.
fn first_stream(data []u8) ![]u8 {
	header := deflate.validate_zlib_header(data)!
	res := deflate.decompress_raw_bounded(data[header.payload_start..], max_tape_bytes)!
	end := header.payload_start + res.consumed
	if end + 4 > data.len || adler32.sum(res.decoded) != binary.big_endian_u32_at(data, end) {
		return error('missing or incorrect tape checksum')
	}
	return res.decoded
}
