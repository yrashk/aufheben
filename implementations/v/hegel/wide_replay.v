module hegel

import encoding.binary
import math.big

pub fn (g WideIntegers) inspect(blob string) !big.Integer {
	data := single_payload(blob)!
	return g.read_integer(data[4..])!
}

fn (g WideIntegers) read_integer(data []u8) !big.Integer {
	if data.len < 2 || data[0] != 0 { return error('expected integer') }
	sub := data[1]
	start := if sub == 10 { 6 } else { 2 }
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
	mut raw := [u8(1), 0, 0, 0]
	g.write_integer(mut raw, x)!
	return encode_envelope(raw)
}

fn (g WideIntegers) write_integer(mut raw []u8, x big.Integer) ! {
	if x < g.low || x > g.high { return error('out of bounds') }
	negative := x < big.zero_int
	magnitude := if negative { x.neg() - big.one_int } else { x }
	n := magnitude.bit_len() / 8 + 1
	if n > max_tape_bytes - raw.len - 6 { return error('integer exceeds tape capacity') }
	raw << [u8(0), 10, 0, 0, 0, 0]
	binary.little_endian_put_u32_at(mut raw, u32(n), raw.len - 4)
	digits, _ := magnitude.bytes()
	for i in 0 .. n {
		b := if i < digits.len { digits[digits.len - 1 - i] } else { u8(0) }
		raw << if negative { ~b } else { b }
	}
}
