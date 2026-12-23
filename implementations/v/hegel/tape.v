module hegel

import encoding.base64
import encoding.binary
import compress.zlib
import math.bits

pub fn encode(nodes []Choice) !string {
	mut raw := []u8{len: 4}
	binary.little_endian_put_u32(mut raw, u32(nodes.len))
	for n in nodes {
		if n.flag {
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
		packed := zlib.compress(raw)!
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
	if blob.len > 65536 || blob.len % 4 != 0 { return error('invalid base64') }
	envelope := base64.decode(blob)
	if envelope.len < 2 || envelope[0] > 1 || base64.encode(envelope) != blob {
		return error('invalid envelope')
	}
	data := if envelope[0] == 1 { zlib.decompress(envelope[1..])! } else { envelope[1..].clone() }
	if data.len < 4 || data.len > 65536 { return error('invalid payload') }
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

fn decode_choices(data []u8) ![]Choice {
	count := binary.little_endian_u32(data)
	if count > 1024 { return error('too many choices') }
	mut nodes := []Choice{}
	mut pos := 4
	for _ in 0 .. int(count) {
		if pos + 2 > data.len { return error('missing tag') }
		tag, sub := data[pos], data[pos + 1]
		pos += 2
		if tag == 1 {
			nodes << Choice{ flag: true, value: i64(sub != 0) }
			continue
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
		nodes << Choice{ value: i64(x) }
		pos += int(size)
	}
	return nodes
}
