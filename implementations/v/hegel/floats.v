module hegel

import math
import math.bits
import encoding.binary

const fraction_mask = (u64(1) << 52) - 1
const negative_zero = u64(1) << 63
const max_double = bits.f64_from_bits(0x7fefffffffffffff)
const max_single = f64(bits.f32_from_bits(0x7f7fffff))

pub struct Floats {
pub:
	width          int = 64
	low            f64 = math.inf(-1)
	high           f64 = math.inf(1)
	allow_nan      ?bool
	allow_infinity ?bool
	minimum        ?f64
}

pub struct FloatTrial {
pub:
	raw   f64
	value f64
}

pub struct FloatDomain {
pub:
	low      f64
	high     f64
	nan_ok   bool
	inf_ok   bool
	minimum  f64
	narrow   bool
	largest  f64
	normal   f64
	tiny     f64
	exponent int
	mantissa int
}

pub fn (g Floats) domain() !FloatDomain {
	if g.width !in [32, 64] || math.is_nan(g.low) || math.is_nan(g.high) || g.low > g.high || (bits.f64_bits(g.low) == 0 && bits.f64_bits(g.high) == negative_zero) {
		return error('invalid float bounds')
	}
	small := g.width == 32
	e, m := if small { 127, 23 } else { 1023, 52 }
	normal := math.ldexp(1, 1 - e)
	tiny := math.ldexp(1, 1 - e - m)
	lower := math.is_inf(g.low, -1)
	upper := math.is_inf(g.high, 1)
	minimum := g.minimum or { if g.low < normal && g.high > -normal { tiny } else { normal } }
	if !(minimum > 0) || minimum > max_double { return error('invalid minimum magnitude') }
	return FloatDomain{
		low:      g.low
		high:     g.high
		nan_ok:   g.allow_nan or { lower && upper }
		inf_ok:   g.allow_infinity or { lower || upper }
		minimum:  minimum
		narrow:   small
		largest:  if small {
			max_single
		} else {
			max_double
		}
		normal:   normal
		tiny:     tiny
		exponent: e
		mantissa: m
	}
}

fn simple_positive(a f64, b f64) f64 {
	if math.ceil(a) <= b { return math.ceil(a) }
	mut h := bits.f64_bits(b)
	for h & fraction_mask != 0 && (h & (h - 1)) >= bits.f64_bits(a) { h &= h - 1 }
	return bits.f64_from_bits(h)
}

fn (d FloatDomain) simplest() f64 {
	if d.low > 0 { return simple_positive(math.max(d.low, d.minimum), d.high) }
	if d.high < 0 { return -simple_positive(math.max(-d.high, d.minimum), -d.low) }
	if d.high == 0 { return d.high }
	return 0
}

pub fn (d FloatDomain) valid(x f64) bool {
	if math.is_nan(x) { return d.nan_ok }
	if math.is_inf(x, 0) && !d.inf_ok { return false }
	if x < d.low || x > d.high { return false }
	if x == 0 {
		return if bits.f64_bits(x) == 0 {
			bits.f64_bits(d.high) != negative_zero
		} else {
			bits.f64_bits(d.low) != 0
		}
	}
	return math.abs(x) >= d.minimum
}

fn (d FloatDomain) pattern(x f64) u64 {
	return if d.narrow { u64(bits.f32_bits(f32(x))) } else { bits.f64_bits(x) }
}

fn (d FloatDomain) real(x u64) f64 {
	return if d.narrow { f64(bits.f32_from_bits(u32(x))) } else { bits.f64_from_bits(x) }
}

fn (d FloatDomain) successor(x f64) f64 {
	if !d.narrow && bits.f64_bits(x) == negative_zero { return 0 }
	if x == 0 { return d.tiny }
	n := d.pattern(x)
	return d.real(if x < 0 { n - 1 } else { n + 1 })
}

fn (mut s Stream) flip() bool { return s.word() >> 63 != 0 }

fn (mut s Stream) between(a u64, b u64) u64 {
	n := b - a + 1
	hi, lo := bits.mul_64(s.word(), n)
	if lo > u64(0) - n {
		extra, _ := bits.mul_64(s.word(), n)
		if lo + extra < lo { return a + hi + 1 }
	}
	return a + hi
}

fn (d FloatDomain) pick(mut s Stream, xs []f64) ?f64 {
	mut pool := []u64{}
	for x in xs {
		b := bits.f64_bits(x)
		if d.valid(x) && b !in pool { pool << b }
	}
	if pool.len == 0 { return none }
	return bits.f64_from_bits(pool[s.index(pool.len)])
}

// A band samples the binary64 exponent before the available significands.
fn band(mut s Stream, a f64, b f64) ?f64 {
	if a > b { return none }
	l, h := bits.f64_bits(a), bits.f64_bits(b)
	base := s.between(l >> 52, h >> 52) << 52
	return bits.f64_from_bits(s.between(math.max(base, l), math.min(base + fraction_mask, h)))
}

fn (d FloatDomain) magnitude(mut s Stream, i int, a f64, b f64) ?f64 {
	m := d.mantissa
	match i {
		1 {
			return band(mut s, math.max(a, d.normal), math.min(b, bits.f64_from_bits(bits.f64_bits(0.1) - 1)))
		}
		2 { return band(mut s, math.max(a, d.tiny), math.min(b, d.normal - d.tiny)) }
		3, 14 {
			l, h := d.pattern(a), d.pattern(math.min(b, d.largest))
			if i == 3 {
				one := d.pattern(1)
				span := u64(1) << u32(m - 1 - s.index(m))
				above := s.flip()
				for below in [above, !above] {
					x, y := if below { one - 2 * span + 1, one - 1 } else { one, one + span - 1 }
					if math.max(l, x) <= math.min(h, y) {
						return d.real(s.between(math.max(l, x), math.min(h, y)))
					}
				}
			} else {
				first := math.max(u64(1), (l + (u64(1) << m) - 1) >> m)
				last := h >> m
				if first <= last {
					v := s.between(first, last) << m
					return d.real(if s.flip() && v > l { v - 1 } else { v })
				}
			}
			return none
		}
		4, 5 {
			half := i == 5
			shift := if half { 0.5 } else { 0.0 }
			lower := math.max(if half { 0.0 } else { 1.0 }, math.ceil(a - shift))
			upper := math.min(if half { f64((u64(1) << m) - 1) } else { f64(u64(1) << (m + 1)) }, math.floor(b - shift))
			if lower > upper { return none }
			l, h := u64(lower), u64(upper)
			k := bits.len_64(l) + s.index(bits.len_64(h) - bits.len_64(l) + 1)
			limit := u64(1) << k
			return f64(s.between(math.max(l, limit >> 1), math.min(h, limit - 1))) + shift
		}
		6 { return band(mut s, math.max(a, math.ldexp(1, d.exponent)), math.min(b, d.largest)) }
		7, 8 {
			k := if i == 7 { (1 + d.exponent) / 2 } else { (1 - d.exponent) / 2 }
			start := math.ldexp(1, k - if i == 7 { 1 } else { 2 })
			end := bits.f64_from_bits(bits.f64_bits(math.ldexp(1, k + 1)) - 1)
			return band(mut s, math.max(a, start), math.min(b, end))
		}
		else { return band(mut s, a, b) }
	}
}

fn (d FloatDomain) signed_sample(mut s Stream, i int) ?f64 {
	first := s.flip()
	for neg in [first, !first] {
		a := math.max(d.minimum, if neg { -d.high } else { d.low })
		b := math.min(max_double, if neg { -d.low } else { d.high })
		if a <= b {
			if x := d.magnitude(mut s, i, a, b) { return if neg { -x } else { x } }
		}
	}
	return none
}

fn (d FloatDomain) fraction(mut s Stream) ?f64 {
	decimal := s.flip()
	q := if decimal { u64(math.pow(10, 1 + s.index(8))) } else { 2 * s.between(1, 500) + 1 }
	mut n := s.between(1, if decimal { 100 * q } else { u64(300) })
	if n % (if decimal { u64(5) } else { q }) == 0 { n++ }
	x := (if s.flip() { -f64(n) } else { f64(n) }) / f64(q)
	if d.valid(x) { return x }
	if d.valid(-x) { return -x }
	if d.high - d.low <= max_double {
		denom := 2 * s.between(1, 500) + 1
		return d.low + (d.high - d.low) * (f64(s.between(1, denom - 1)) / f64(denom))
	}
	return none
}

fn (d FloatDomain) category(mut s Stream, i int) ?f64 {
	match i {
		0 {
			return d.pick(mut s, [d.low, d.high, d.successor(d.low), d.low + 1, d.high - 1,
				-d.successor(-d.high)])
		}
		9 {
			if !d.nan_ok { return none }
			sign := s.word() & negative_zero
			nan_bits := if s.flip() { u64(1) << 51 } else { s.between(1, fraction_mask) }
			return bits.f64_from_bits(sign | 0x7ff0000000000000 | nan_bits)
		}
		10 { return d.pick(mut s, [math.inf(1), math.inf(-1)]) }
		11 { return d.pick(mut s, [d.largest, -d.largest]) }
		12 {
			limit := math.ldexp(1, d.mantissa + 1)
			return d.pick(mut s, [limit, -limit])
		}
		13 { return d.pick(mut s, [0.0, bits.f64_from_bits(negative_zero)]) }
		15 { return d.fraction(mut s) }
		16 { return none }
		else { return d.signed_sample(mut s, i) }
	}
}

fn (d FloatDomain) sample(mut s Stream) f64 {
	u := s.unit()
	mut acc := 0.0
	for i, w in s.floats {
		acc += w
		if u < acc {
			if x := d.category(mut s, i) {
				if d.valid(x) { return x }
			}
			break
		}
	}
	if s.flip() {
		if x := d.signed_sample(mut s, 16) { return x }
	}
	t := s.unit()
	x := math.max(d.low, -max_double) * (1 - t) + math.min(d.high, max_double) * t
	return if d.valid(x) { x } else { d.simplest() }
}

fn (d FloatDomain) project(raw f64) f64 {
	if !d.narrow || math.is_inf(raw, 0) || math.is_nan(raw) { return raw }
	x := f64(f32(raw))
	if !math.is_inf(x, 0) { return x }
	a, b := math.max(d.low, -max_single), math.min(d.high, max_single)
	return f64(f32(a + (b - a) * (f64(bits.f64_bits(raw) & fraction_mask) / f64(fraction_mask))))
}

pub fn (d FloatDomain) generate(s Settings) ![]FloatTrial {
	if s.budget < 1 { return error('invalid budget') }
	mut parent := root(s.seed)
	mut trials := []FloatTrial{}
	for i in 0 .. s.budget {
		mut raw := d.simplest()
		if i > 0 || s.budget == 1 {
			mut child := parent.spawn_case()
			raw = d.sample(mut child)
		}
		trials << FloatTrial{ raw: raw, value: d.project(raw) }
	}
	return trials
}

// Only the raw binary64 word goes on tape, even for binary32 generators.
pub fn (d FloatDomain) replay(blob string) !(FloatTrial, string) {
	raw := single_payload(blob)!
	if raw.len != 13 || raw[4] != 2 { return error('expected a float choice') }
	x := bits.f64_from_bits(binary.little_endian_u64(raw[5..]))
	if !d.valid(x) { return error('float outside domain') }
	return FloatTrial{ raw: x, value: d.project(x) }, encode_envelope(raw)!
}

pub fn (d FloatDomain) blob(x f64) !string {
	if !d.valid(x) { return error('float outside domain') }
	mut raw := []u8{len: 13}
	raw[0] = 1
	raw[4] = 2
	binary.little_endian_put_u64(mut raw[5..], bits.f64_bits(x))
	return encode_envelope(raw)!
}
