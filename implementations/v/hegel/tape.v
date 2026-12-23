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

pub fn decode(blob string) ![]Choice {
	data := payload(blob)!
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
		if size > 8 || pos + int(size) > data.len { return error('invalid integer') }
		signed := sub < 5 || sub == 10
		mut x := if size > 0 && signed && data[pos + int(size) - 1] >= 128 {
			max_u64
		} else {
			u64(0)
		}
		for i := int(size) - 1; i >= 0; i-- { x = (x << 8) | u64(data[pos + i]) }
		if !signed && i64(x) < 0 { return error('unsigned overflow') }
		nodes << Choice{ value: i64(x) }
		pos += int(size)
	}
	return nodes
}
