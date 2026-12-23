module hegel

import math
import math.bits

// SplitMix64 seeds xoshiro256++. Each callback has its own entropy.
struct Stream {
mut:
	state   [4]u64
	weights [4]f64
	floats  [17]f64
}

fn root(seed u64) Stream {
	mut s := Stream{}
	for i in 0 .. 4 {
		mut x := seed + u64(i + 1) * u64(0x9e3779b97f4a7c15)
		x = (x ^ (x >> 30)) * u64(0xbf58476d1ce4e5b9)
		x = (x ^ (x >> 27)) * u64(0x94d049bb133111eb)
		s.state[i] = x ^ (x >> 31)
	}
	return s
}

fn (mut s Stream) word() u64 {
	a, b, c, d := s.state[0], s.state[1], s.state[2], s.state[3]
	s.state = [a ^ d ^ b, b ^ c ^ a, c ^ a ^ (b << 17), bits.rotate_left_64(d ^ b, 45)]!
	return bits.rotate_left_64(a + d, 23) + a
}

fn (mut s Stream) unit() f64 {
	return f64(s.word() >> 11) / 9007199254740992.0
}

fn (mut s Stream) gamma(a f64) f64 {
	if a < 1 {
		higher := s.gamma(a + 1)
		return higher * math.pow(s.unit(), 1 / a)
	}
	d := a - 1.0 / 3.0
	c := 1 / math.sqrt(9 * d)
	for {
		radius := math.sqrt(-2 * math.log(1 - s.unit()))
		x := radius * math.cos(2 * math.pi * s.unit())
		t := 1 + c * x
		if t <= 0 { continue }
		v := t * t * t
		u := s.unit()
		if u < 1 - 0.0331 * x * x * x * x || math.log(u) < 0.5 * x * x + d * (1 - v + math.log(v)) {
			return d * v
		}
	}
	return 0
}

fn (mut s Stream) spawn_case() Stream {
	mut next := Stream{}
	for i in 0 .. 4 { next.state[i] = s.word() }
	mut sum := 0.0
	for i, a in [0.08, 0.8, 0.12, 2.2] {
		next.weights[i] = next.gamma(a)
		sum += next.weights[i]
	}
	for i in 0 .. 4 { next.weights[i] /= sum }
	// The reference prepares the float distribution even in integer-only tests.
	sum = 0
	for i in 0 .. 17 {
		next.floats[i] = next.gamma(if i == 16 {
			4.0
		} else if i >= 9 && i <= 13 {
			0.125
		} else {
			0.25
		})
		sum += next.floats[i]
	}
	for i in 0 .. 17 { next.floats[i] /= sum }
	return next
}

fn (mut s Stream) index(n int) int {
	mut x := (s.word() >> 32) * u64(n)
	if (x & 0xffffffff) > u64(0x100000000) - u64(n) { x += ((s.word() >> 32) * u64(n)) >> 32 }
	return int(x >> 32)
}

fn (mut s Stream) coin(p f64) bool {
	if p == 0 || p == 1 { return p == 1 }
	return s.word() < u64(p * 18446744073709551616.0)
}

fn special_values() []i64 {
	mut xs := []i64{}
	for i in -8 .. 9 { xs << i64(i) }
	for i in 4 .. 14 {
		n := i64(1) << i
		xs << [n, n - 1, -n, 1 - n]
	}
	for i in [15, 31] {
		n := i64(1) << i
		xs << [-n, n - 1]
	}
	xs << [min_i64, max_i64]
	xs.sort()
	return xs
}

fn landmarks(mut xs []i64, n i64) {
	for d in -1 .. 2 {
		xs << [n + d, -(n + d)]
	}
}

fn diffuse_values() []i64 {
	mut xs := []i64{}
	for i in 16 .. 63 { landmarks(mut xs, i64(1) << i) }
	xs << [min_i64, min_i64 + 1, max_i64]
	mut f := i64(1)
	mut n := i64(1)
	for i in 1 .. 21 {
		f *= i
		if i < 19 { n *= 10 }
		if i >= 5 && i < 19 { landmarks(mut xs, n) }
		if i >= 9 { landmarks(mut xs, f) }
	}
	for p in [i64(510510), 6469693230, 304250263527210] { landmarks(mut xs, p) }
	xs.sort()
	return xs
}

const special = special_values()
const diffuse = diffuse_values()

const unsigned_special = special.filter(it >= 0).map(u64(it))
const unsigned_diffuse = unsigned_landmarks()

fn unsigned_landmarks() []u64 {
	mut xs := diffuse.filter(it >= 0).map(u64(it))
	sign := u64(1) << 63
	decimal := u64(10000000000000000000)
	xs << [sign, sign + 1, decimal - 1, decimal, decimal + 1, max_u64]
	return xs
}

fn subset[T](xs []T, lo T, hi T) []T {
	mut found := []T{}
	for x in xs {
		if x > hi { break }
		if x >= lo { found << x }
	}
	return found
}

const edge = 0.4544300216602538
const beta = 0.09113995667949251
const alpha = 1.5128493557095921
const right = 0.6996197804195076

fn cdf(x f64) f64 {
	if math.abs(x) <= 256 { return edge + beta * ((x + 256) / 512) }
	z := math.log2(1 + math.abs(x)) / 13
	outer := 0.5 + math.copysign(0.5, x) * (z / math.sqrt(2 + z * z))
	return if x < 0 { alpha * outer } else { edge + beta + alpha * (outer - right) }
}

fn inverse(u f64) f64 {
	if u > edge && u < edge + beta { return -256 + 512 * ((u - edge) / beta) }
	p := if u <= edge { u / alpha } else { right + (u - edge - beta) / alpha }
	y := 13 * ((2 * p - 1) / math.sqrt(2 * p * (1 - p)))
	return math.copysign(tail_expm1(math.abs(y) * math.ln2), y)
}

// Multiply the next 128 random bits by n and return the upper limb.
fn (mut s Stream) uniform(n u64) u64 {
	lo := s.word()
	hi := s.word()
	carry, _ := bits.mul_64(lo, n)
	result, rem := bits.mul_64(hi, n)
	return result + u64(rem + carry < rem)
}

fn (mut s Stream) integer(lo i64, hi i64) i64 {
	return s.sample[i64](lo, hi, special, diffuse, -9223372036854775808.0, 9223372036854775808.0)
}

fn (mut s Stream) unsigned(lo u64, hi u64) u64 {
	return s.sample[u64](lo, hi, unsigned_special, unsigned_diffuse, 0.0, 18446744073709551616.0)
}

fn (mut s Stream) sample[T](lo T, hi T, common []T, rare []T, lower f64, upper f64) T {
	if lo == hi { return lo }
	u := s.unit()
	span := u64(hi) - u64(lo)
	if span < 256 {
		mut pool := [lo, hi]
		for xs in [common, rare] {
			for x in xs {
				if x >= hi { break }
				// The narrow pool is a union. A signed boundary can also
				// be a neighbor of a power of two in the rare set.
				if x > lo && x !in pool { pool << x }
			}
		}
		if u < math.min(0.5, 0.01 * pool.len) {
			pool.sort()
			return pool[s.index(pool.len)]
		}
	} else {
		a := s.weights[0]
		b := a + s.weights[1]
		if u < a { return [lo, hi, lo + 1, hi - 1][s.index(4)] }
		if u < b {
			pool := subset[T](common, lo, hi)
			if pool.len > 0 { return pool[s.index(pool.len)] }
		}
		if u < b + s.weights[2] {
			pool := subset[T](rare, lo, hi)
			if pool.len > 0 { return pool[s.index(pool.len)] }
		}
	}
	low := cdf(f64(lo) - 0.5)
	high := cdf(f64(hi) + 0.5)
	if high - low < 1.0e-13 { return T(u64(lo) + s.uniform(span + 1)) }
	x := math.round(inverse(low + s.unit() * (high - low)))
	if x >= upper { return hi }
	if x <= lower { return lo }
	return math.min(hi, math.max(lo, T(x)))
}

// SunPro positive-tail expm1 reduction, see LICENSE.expm1. The final
// rounding changes exact integer draws in the far tails.
fn tail_expm1(v f64) f64 {
	k := math.round(v * 1.4426950408889634)
	hi := v - k * 0.6931471803691238
	lo := k * 1.9082149292705877e-10
	x := hi - lo
	c := hi - x - lo
	h := 0.5 * x * x
	mut poly := 0.0
	for a in [-2.0109921818362437e-7, 4.008217827329362e-6, -7.936507578674879e-5,
		0.0015873015872548146, -0.03333333333333313, 1.0] {
		poly = a + h * poly
	}
	t := 3 - poly * 0.5 * x
	e := x * (h * ((poly - t) / (6 - x * t)) - c) - c - h
	scale := math.ldexp(1.0, int(k))
	if k > 56 { return (x - e + 1) * scale - 1 }
	if k < 20 { return (x - e + (1 - 1 / scale)) * scale }
	return (x - (e + 1 / scale) + 1) * scale
}
