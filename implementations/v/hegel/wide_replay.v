module hegel

import encoding.binary
import math.big

pub fn (g WideIntegers) inspect(blob string) !big.Integer {
	data := single_payload(blob)!
	if data.len < 6 || data[4] != 0 { return error('expected integer') }
	sub := data[5]
	start := if sub == 10 { 10 } else { 6 }
	digits := data[start..].reverse()
	mut x := big.integer_from_bytes(digits)
	if (sub < 5 || sub == 10) && digits.len > 0 && digits[0] >= 128 {
		x -= big.one_int.left_shift(u32(8 * digits.len))
	}
	if x < g.low || x > g.high { return error('out of bounds') }
	return x
}

pub fn (g WideIntegers) replay(blob string, fails fn (big.Integer) bool) !big.Integer {
	x := g.inspect(blob)!
	if !fails(x) { return error('did not reproduce') }
	return x
}

pub fn (g WideIntegers) blob(x big.Integer) !string {
	if x < g.low || x > g.high { return error('out of bounds') }
	negative := x < big.zero_int
	magnitude := if negative { x.neg() - big.one_int } else { x }
	n := magnitude.bit_len() / 8 + 1
	if n > 1088 / 8 + 1 { return error('unsupported integer') }
	mut raw := []u8{len: 10}
	raw[0] = 1
	raw[5] = 10
	binary.little_endian_put_u32_at(mut raw, u32(n), 6)
	digits, _ := magnitude.bytes()
	for i in 0 .. n {
		b := if i < digits.len { digits[digits.len - 1 - i] } else { u8(0) }
		raw << if negative { ~b } else { b }
	}
	return encode_envelope(raw)
}
