module hegel

import math
import math.big

pub struct WideIntegers {
pub:
	low  big.Integer
	high big.Integer
}

fn clipped(x big.Integer, low big.Integer, high big.Integer) big.Integer {
	if x < low { return low }
	if x > high { return high }
	return x
}

// Rebuild an integral double from its significand. Converting through
// a machine integer would lose the upper bits of far-tail choices.
fn integral(x f64) big.Integer {
	if x == 0 { return big.zero_int }
	b := math.f64_bits(math.abs(x))
	exp := int(b >> 52) - 1075
	m := big.integer_from_u64((b & 0xfffffffffffff) | 0x10000000000000)
	n := if exp >= 0 { m.left_shift(u32(exp)) } else { m.right_shift(u32(-exp)) }
	return if x < 0 { n.neg() } else { n }
}

fn (mut s Stream) product128(n big.Integer) big.Integer {
	lo := big.integer_from_u64(s.word())
	hi := big.integer_from_u64(s.word())
	return (hi.left_shift(64) + lo) * n
}

fn (mut s Stream) uniform128(n big.Integer) big.Integer {
	base := big.one_int.left_shift(128)
	mut p := s.product128(n)
	if p.bitwise_and(base - big.one_int) > base - n {
		p += s.product128(n).right_shift(128)
	}
	return p.right_shift(128)
}

fn wide_landmarks() []big.Integer {
	mut xs := diffuse.map(big.integer_from_i64(it))
	one := big.one_int
	primorial := big.integer_from_u64(3258915847719004473) * big.integer_from_int(10)
	for n in [one.left_shift(63), one.left_shift(64), one.left_shift(65),
		big.integer_from_u64(10000000000000000000), primorial] {
		for x in [n - one, n, n + one] {
			if x !in xs { xs << x }
			if x.neg() !in xs { xs << x.neg() }
		}
	}
	xs.sort(a < b)
	return xs
}

const wide_diffuse = wide_landmarks()
const wide_special = special.map(big.integer_from_i64(it))

fn (mut s Stream) magnitude(reach big.Integer) big.Integer {
	lower := cdf(-0.5)
	upper := cdf(math.min(reach.str().f64(), 1.7976931348623157e308) + 0.5)
	x := inverse(lower + s.unit() * (upper - lower))
	size := if math.is_inf(x, 0) {
		reach
	} else {
		clipped(integral(math.floor(x + 0.5)), big.zero_int, reach)
	}
	if size == big.zero_int { return size }
	base := big.one_int.left_shift(u32(size.bit_len() - 1))
	room := clipped(reach - base, big.zero_int, base - big.one_int)
	width := room.bit_len()
	mask := big.one_int.left_shift(u32(width)) - big.one_int
	for {
		mut candidate := big.zero_int
		for i := 0; i < width; i += 8 {
			candidate += big.integer_from_u64((s.word() >> 32) & 255).left_shift(u32(i))
		}
		candidate = candidate.bitwise_and(mask)
		if candidate <= room { return base + candidate }
	}
	return big.zero_int
}

fn (g WideIntegers) draw(mut s Stream) big.Integer {
	lo, hi := g.low, g.high
	if lo == hi { return lo }
	one := big.one_int
	limit := one.left_shift(127)
	large := lo < limit.neg() || hi >= limit
	span := hi - lo
	u := s.unit()
	if !large && span.bit_len() <= 8 {
		mut pool := [lo, hi]
		for source in [wide_special, wide_diffuse] {
			for x in subset[big.Integer](source, lo, hi) {
				if x !in pool { pool << x }
			}
		}
		if u < math.min(0.5, 0.01 * pool.len) {
			pool.sort(a < b)
			return pool[s.index(pool.len)]
		}
	} else {
		a := s.weights[0]
		b := a + s.weights[1]
		if u < a {
			n := if span == one {
				2
			} else if span == one + one {
				3
			} else {
				4
			}
			return [lo, hi, lo + one, hi - one][s.index(n)]
		}
		if u < b {
			pool := subset[big.Integer](wide_special, lo, hi)
			if pool.len > 0 { return pool[s.index(pool.len)] }
		}
		if u < b + s.weights[2] {
			mut pool := []big.Integer{}
			if large {
				width := math.min(128, span.bit_len())
				for i in 0 .. 2 * width {
					x := if i < width {
						one.left_shift(u32(width - i)).neg()
					} else {
						one.left_shift(u32(i - width + 1))
					}
					if lo <= x && x <= hi { pool << x }
				}
			} else {
				pool = subset[big.Integer](wide_diffuse, lo, hi)
			}
			if pool.len > 0 { return pool[s.index(pool.len)] }
		}
	}
	if large {
		center := clipped(big.zero_int, lo, hi)
		below, above := center - lo, hi - center
		d := s.magnitude(if below > above { below } else { above })
		if d <= below && (d > above || s.word() >> 63 == 1) { return center - d }
		return center + d
	}
	a := cdf(lo.str().f64() - 0.5)
	b := cdf(hi.str().f64() + 0.5)
	if b - a < 1.0e-13 { return lo + s.uniform128(span + one) }
	x := math.round(inverse(a + s.unit() * (b - a)))
	if math.is_inf(x, 0) { return if x < 0 { lo } else { hi } }
	return clipped(integral(x), lo, hi)
}

fn (g WideIntegers) validate_settings(s Settings) ! {
	if s.budget < 1 || g.low > g.high {
		return error('unsupported program')
	}
}

pub fn (g WideIntegers) generate(s Settings) ![]big.Integer {
	return g.check(s, fn (_ big.Integer) Verdict {return .pass})!.trace.map(it.value)
}

pub struct WideChoice {
pub:
	low   big.Integer
	high  big.Integer
	value big.Integer
}

// The mutation scheduler needs only equality of values and domains.
// Intern exact values to reuse its slot selection without narrowing them.
fn wide_id(mut ids map[string]i64, mut values []big.Integer, x big.Integer) i64 {
	key := x.str()
	if id := ids[key] { return id }
	id := i64(values.len)
	ids[key] = id
	values << x
	return id
}

pub fn (g WideIntegers) dependent(s Settings) ![][]WideChoice {
	g.validate_settings(s)!
	mut rng := root(s.seed)
	mut rows := [][]WideChoice{}
	mut values := []big.Integer{}
	mut ids := map[string]i64{}
	mut seen := map[string]bool{}
	mut source := Event{}
	mut attempts := 0
	series := Series{ kind: .dependent }
	for i in 0 .. s.budget {
		mut prefix := []i64{}
		for attempts > 0 {
			attempts--
			candidate := series.mutate(mut rng, source)
			if candidate.len > 0 && candidate.map(it.str()).join(',') !in seen {
				prefix = candidate.clone()
				break
			}
		}
		minimal := s.budget > 1 && i == 0
		mut child := if minimal { Stream{} } else { rng.spawn_case() }
		mut row := []WideChoice{}
		mut nodes := []Choice{}
		mut draws := []i64{}
		for j in 0 .. 3 {
			mut low, mut high := g.low, g.high
			if j == 2 {
				low, high = row[0].value, row[1].value
				if low > high { low, high = high, low }
			}
			mut x := clipped(big.zero_int, low, high)
			if prefix.len > 0 {
				donor := values[int(prefix[j])]
				if donor >= low && donor <= high { x = donor }
			} else if !minimal {
				domain := WideIntegers{ low: low, high: high }
				x = domain.draw(mut child)
			}
			row << WideChoice{ low: low, high: high, value: x }
			id := wide_id(mut ids, mut values, x)
			draws << id
			nodes << Choice{
				low: wide_id(mut ids, mut values, low)
				high: wide_id(mut ids, mut values, high)
				value: id
			}
		}
		rows << row
		seen[draws.map(it.str()).join(',')] = true
		if i >= 9 && prefix.len == 0 {
			source = Event{ draws: draws, nodes: nodes }
			attempts = 5
		}
	}
	return rows
}
