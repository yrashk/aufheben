module hegel

import encoding.binary
import encoding.utf8
import math

pub struct Sized {
pub:
	bytes_only bool
	minimum    int
	maximum    int
	low        int
	high       int = 0x10ffff
	limit      int = 0x10ffff
	include    string
	exclude    string
}

pub struct SizedGenerator {
pub:
	spec      Sized
	intervals [][]int
mut:
	size  int
	start int
	stop  int
	pool  [][]u8
}

fn (s Sized) ranges() ![][]int {
	if s.bytes_only { return [][]int{} }
	if s.low < 0 || s.high > 0x10ffff || s.limit < 0 || !utf8.validate_str(s.include) || !utf8.validate_str(s.exclude) {
		return error('invalid character bounds')
	}
	mut spans := [][]int{}
	mut excluded := s.exclude.runes()
	excluded.sort()
	// Unicode scalar values omit surrogate code points.
	for pair in [[0, 0xd7ff], [0xe000, 0x10ffff]] {
		mut lo := math.max(s.low, pair[0])
		hi := math.min(math.min(s.high, s.limit), pair[1])
		for r in excluded {
			x := int(r)
			if x < lo || x > hi { continue }
			if lo < x { spans << [lo, x - 1] }
			lo = x + 1
		}
		if lo <= hi { spans << [lo, hi] }
	}
	for r in s.include.runes() {
		if int(r) > s.limit || r in excluded { return error('invalid inclusion') }
		spans << [int(r), int(r)]
	}
	spans.sort(a[0] < b[0])
	mut out := [][]int{}
	for span in spans {
		if out.len > 0 && span[0] <= out.last()[1] + 1 {
			out[out.len - 1][1] = math.max(span[1], out.last()[1])
		} else {
			out << span
		}
	}
	return out
}

// Visit the ASCII digit and letter region first, then the smaller
// code points in reverse order, then the rest of the scalar domain.
fn (g SizedGenerator) at(i int) rune {
	mut j := if i < g.stop - g.start {
		i + g.start
	} else if i < g.stop {
		g.stop - 1 - i
	} else {
		i
	}
	for span in g.intervals {
		width := span[1] - span[0] + 1
		if j < width { return rune(span[0] + j) }
		j -= width
	}
	panic('domain index out of bounds')
}

fn (g SizedGenerator) accepts(rs []rune) bool {
	if rs.len < g.spec.minimum || rs.len > g.spec.maximum { return false }
	for r in rs {
		mut found := false
		for span in g.intervals {
			if int(r) >= span[0] && int(r) <= span[1] {
				found = true
				break
			}
		}
		if !found { return false }
	}
	return true
}

pub fn (s Sized) prepare() !SizedGenerator {
	if s.minimum < 0 || s.maximum < s.minimum || s.maximum > 1024 { return error('invalid sizes') }
	mut g := SizedGenerator{ spec: s, intervals: s.ranges()! }
	for span in g.intervals {
		g.size += span[1] + 1 - span[0]
		g.start += math.max(0, math.min(span[1] + 1, 48) - span[0])
		g.stop += math.max(0, math.min(span[1] + 1, 90) - span[0])
	}
	g.stop = math.min(g.size, g.stop + 1)
	if s.bytes_only {
		g.pool << []u8{len: s.minimum}
		if s.minimum == 0 && s.maximum > 0 { g.pool << [u8(0)] }
		if s.minimum <= 1 && s.maximum >= 1 { g.pool << [u8(255)] }
	} else if g.size == 0 {
		if s.minimum != 0 { return error('empty alphabet') }
		g.pool << []u8{}
	} else {
		first := g.at(0).str()
		// Keep duplicates. They contribute to the edge-case probability.
		for i, n in [s.minimum, 0, 1, 2] {
			if n >= s.minimum && n <= s.maximum && !(i == 1 && s.maximum == 0) {
				g.pool << first.repeat(n).bytes()
			}
		}
		for text in text_constants {
			if g.accepts(text.runes()) { g.pool << text.bytes() }
		}
	}
	return g
}

fn (g SizedGenerator) length(mut rng Stream) int {
	delta := g.spec.maximum - g.spec.minimum
	if delta == 0 { return g.spec.minimum }
	u := rng.unit()
	if u == 0 { return g.spec.maximum }
	mean := math.min(f64(math.max(g.spec.minimum, 5)), f64(delta) / 2)
	return math.min(g.spec.maximum, g.spec.minimum + int(math.log(u) / math.log(1 - 1 / (2 + mean))))
}

fn (g SizedGenerator) draw(mut rng Stream) []u8 {
	if rng.unit() < math.min(0.5, f64(g.pool.len) * 0.01) {
		return g.pool[rng.index(g.pool.len)].clone()
	}
	if g.spec.bytes_only {
		n := g.length(mut rng)
		mut buf := []u8{len: n}
		for i in 0 .. n { buf[i] = u8(rng.word() >> 32) }
		return buf
	}
	count := 1 + rng.index(math.min(10, g.size))
	mut chars := []rune{cap: count}
	for _ in 0 .. count {
		i := if g.size <= 256 {
			rng.index(g.size)
		} else if rng.unit() < 0.2 {
			256 + rng.index(g.size - 256)
		} else {
			rng.index(256)
		}
		chars << g.at(i)
	}
	n := g.length(mut rng)
	mut rs := []rune{cap: n}
	for _ in 0 .. n { rs << chars[rng.index(count)] }
	return rs.string().bytes()
}

// Text values use UTF-8. Their sizes and tape offsets count Unicode scalars.
pub fn (g SizedGenerator) generate(s Settings) ![][]u8 {
	if s.budget < 1 { return error('invalid budget') }
	if !g.spec.bytes_only && g.size == 0 { return [[]u8{}] }
	mut parent := root(s.seed)
	mut values := [][]u8{cap: s.budget}
	if s.budget > 1 { values << g.pool[0].clone() }
	for values.len < s.budget {
		mut rng := parent.spawn_case()
		values << g.draw(mut rng)
	}
	return values
}

pub fn (g SizedGenerator) blob(value []u8) !string {
	mut raw := []u8{len: 9}
	raw[0] = 1
	if g.spec.bytes_only {
		if value.len < g.spec.minimum || value.len > g.spec.maximum { return error('invalid size') }
		raw[4] = 3
		binary.little_endian_put_u32_at(mut raw, u32(value.len), 5)
		raw << value
	} else {
		text := value.bytestr()
		rs := text.runes()
		if !utf8.validate_str(text) || !g.accepts(rs) { return error('invalid text') }
		if g.size == 0 { return encode_envelope([]u8{len: 4}) }
		raw[4] = 4
		binary.little_endian_put_u32_at(mut raw, u32(rs.len), 5)
		for r in rs {
			mut buf := []u8{len: 4}
			binary.little_endian_put_u32(mut buf, u32(r))
			raw << buf
		}
	}
	return encode_envelope(raw)
}

pub fn (g SizedGenerator) replay(blob string) ![]u8 {
	data := single_payload(blob)!
	count := binary.little_endian_u32(data)
	if !g.spec.bytes_only && g.size == 0 && count == 0 && data.len == 4 { return []u8{} }
	if count != 1 || data.len < 9 || data[4] != (if g.spec.bytes_only { 3 } else { 4 }) {
		return error('invalid sized tape')
	}
	n := binary.little_endian_u32(data[5..])
	if n < u32(g.spec.minimum) || n > u32(g.spec.maximum) || data.len != 9 + int(n) * (if g.spec.bytes_only {
		1
	} else {
		4
	}) {
		return error('invalid size')
	}
	if g.spec.bytes_only { return data[9..].clone() }
	mut rs := []rune{cap: int(n)}
	for i in 0 .. int(n) {
		cp := binary.little_endian_u32(data[9 + 4 * i..])
		if cp > 0x10ffff || (cp >= 0xd800 && cp <= 0xdfff) { return error('invalid scalar') }
		rs << rune(cp)
	}
	if g.size == 0 || !g.accepts(rs) { return error('invalid alphabet') }
	return rs.string().bytes()
}
