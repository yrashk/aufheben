module hegel

import math
import math.bits

// Distances from the nearest legal zero. Reflect negative-only ranges.
struct Reducer {
	low    i64
	high   i64
	origin i64
	sign   i64
	coarse bool
mut:
	runner Runner
	best   i64
	seen   map[i64]bool
}

fn rank(x i64) u64 {
	return 2 * u64(math.abs(x)) - u64(x > 0)
}

fn (mut s Reducer) try_value(x i64, probe bool) bool {
	if x == s.best { return true }
	lower := rank(x) < rank(s.best)
	if x < s.low || x > s.high || (!lower && !probe) { return false }
	if x !in s.seen {
		s.seen[x] = s.runner.invoke(s.origin + s.sign * x, .shrink, lower && !(s.coarse && x == 0))
	}
	if lower && s.seen[x] {
		s.best = x
		return true
	}
	return false
}

fn (mut s Reducer) magnitude(x i64) bool {
	return s.try_value(x, false) || (x > 0 && s.try_value(-x, false))
}

fn (mut s Reducer) neighbor(x i64, delta i64) {
	paired := math.min(-s.low, s.high)
	idx := if math.abs(x) <= paired { i64(rank(x)) } else { math.abs(x) + paired }
	j := idx + delta
	if j < 0 || j > s.high - s.low { return }
	n := if j > 2 * paired {
		if s.high > -s.low { j - paired } else { paired - j }
	} else if j % 2 == 1 {
		j / 2 + 1
	} else {
		-(j / 2)
	}
	s.try_value(n, true)
}

fn (mut s Reducer) binary() {
	if s.sign < 0 { return }
	mut low := i64(0)
	mut high := s.best
	for high - low > 1 {
		mid := low + (high - low) / 2
		if s.try_value(mid, false) { high = mid } else { low = mid }
	}
}

enum Step {
	mask
	shift
	pair
	single
}

fn (s Reducer) active_value() i64 { return s.best }

fn test_step[T](mut s T, mode Step, x i64, k i64) bool {
	width := bits.len_64(u64(x))
	return match mode {
		.mask { k < width && s.magnitude(x & ((i64(1) << (width - k)) - 1)) }
		.shift { k < 128 && s.magnitude(if k >= 63 { i64(0) } else { x >> k }) }
		.pair { k <= x / 2 && s.magnitude(x - k * 2) }
		.single { k <= x && s.magnitude(x - k) }
	}
}

fn search[T](mut s T, mode Step) {
	x := math.abs(s.active_value())
	mut k := i64(1)
	for test_step(mut s, mode, x, k) {
		if k > max_i64 / 2 { return }
		k = if k < 5 { k + 1 } else { 2 * k }
	}
	if k <= 5 { return }
	mut a := k / 2
	for k - a > 1 {
		m := a + (k - a) / 2
		if test_step(mut s, mode, x, m) { a = m } else { k = m }
	}
}

fn strip(n i64, d i64) i64 {
	mut x := n
	for x > 0 && x % d == 0 { x /= d }
	return x
}

fn simplify[T](mut s T) {
	s.magnitude(0)
	s.magnitude(1)
	search(mut s, .mask)
	x := math.abs(s.active_value())
	width := bits.len_64(u64(x))
	if width > 8 {
		s.magnitude(x >> (width - 8))
		s.magnitude(x & 255)
	}
	for s.active_value() != 0 {
		before := math.abs(s.active_value())
		search(mut s, .shift)
		for d in [3, 5, 7, 10] {
			if math.abs(s.active_value()) >= d { s.magnitude(math.abs(s.active_value()) / d) }
		}
		mut n := math.abs(s.active_value())
		for d := i64(2); d <= 1000 && d * d <= n; d++ {
			q := strip(n, d)
			if q < n && d > 7 { s.magnitude(math.abs(s.active_value()) / d) }
			n = q
		}
		if n > 7 { s.magnitude(math.abs(s.active_value()) / n) }
		for base in [10, 2] {
			m := math.abs(s.active_value())
			if m == 0 { break }
			power := m / strip(m, base)
			if power > 1 && power < m { s.magnitude(power) }
		}
		search(mut s, .pair)
		search(mut s, .single)
		if before == math.abs(s.active_value()) { break }
	}
	size := bits.len_64(u64(math.abs(s.active_value())))
	if size > 8 {
		mut step := 1
		for k := 2; k < size; k += step {
			if s.try_value(s.active_value() / (i64(1) << (size - k)), false) { break }
			if k >= 8 && (k & (k - 1)) == 0 { step = k / 2 }
		}
	}
}

enum Pass {
	delete_leaf
	zero
	positive
	simplify
	binary
	adjacent
	bounds
	neighbors
}

fn (mut s Reducer) run_pass(pass Pass, depth int) {
	match pass {
		.delete_leaf { s.interrupt(depth, 9) }
		.zero { s.try_value(0, false) }
		.positive {
			if s.best < 0 { s.try_value(-s.best, false) }
		}
		.simplify { simplify(mut s) }
		.binary { s.binary() }
		.adjacent {
			x := s.best
			s.binary()
			y := if x > 0 { x - 1 } else { x + 1 }
			if x != 0 && s.best == x && y !in s.seen {
				s.seen[y] = s.runner.invoke(s.origin + s.sign * y, .shrink, false)
			}
		}
		.bounds {
			s.neighbor(s.best, 1)
			s.try_value(if s.high > -s.low { s.high } else { s.low }, true)
		}
		.neighbors {
			x := s.best
			for i in 1 .. 6 {
				s.neighbor(x, i)
				s.neighbor(x, -i)
			}
		}
	}
}

fn (mut r Runner) shrink(x i64) !i64 {
	return r.shrink_at(x, 0)!
}

fn (mut r Runner) shrink_at(x i64, depth int) !i64 {
	lo, hi := r.gen.low, r.gen.high
	if u64(hi) - u64(lo) > u64(max_i64) - 5 { return error('shrink distance too large') }
	origin := math.max(lo, math.min(hi, i64(0)))
	sign := if hi < 0 { i64(-1) } else { i64(1) }
	initial := sign * (x - origin)
	mut s := Reducer{
		runner: r
		low:    if sign < 0 { i64(0) } else { lo - origin }
		high:   if sign < 0 { hi - lo } else { hi - origin }
		best:   initial
		origin: origin
		sign:   sign
		coarse: depth == 0 && lo == 0 && x <= 10
	}
	s.seen[initial] = true
	s.descend(0, depth)
	r.trace = s.runner.trace.clone()
	return origin + sign * s.best
}

fn (mut s Reducer) descend(level int, depth int) {
	if level < depth {
		// Only descent can improve a chain. Retry that pass first on
		// improvement, then repeat the interrupted structural attempts.
		if level > 0 { s.interrupt(level, 9) }
		s.interrupt(level + 1, 1)
		start := s.best
		for {
			old := s.best
			s.descend(level + 1, depth)
			if old == s.best { break }
		}
		if start != s.best {
			s.descend(level + 1, depth)
			if level > 0 { s.interrupt(level, 9) }
			s.interrupt(level + 1, 1)
		}
		return
	}
	mut order := [Pass.zero, .positive, .simplify, .binary, .adjacent, .bounds, .neighbors]
	if depth > 0 { order.insert(1, Pass.delete_leaf) }
	for {
		mut improved := []Pass{}
		mut idle := []Pass{}
		for pass in order {
			start := s.best
			for {
				before := s.best
				s.run_pass(pass, depth)
				if s.best == before || pass == .neighbors { break }
			}
			if s.best != start { improved << pass } else { idle << pass }
		}
		if improved.len == 0 {
			return
		}
		improved << idle
		order = improved.clone()
	}
}
