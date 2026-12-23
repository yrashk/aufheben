module hegel

import math

// Both integers live in one child. In contrast to sibling reduction,
// proposals can move both coordinates at once and compare lexicographically.
struct ChildPair {
	axes     []Axis
	depth    int
	property BranchProperty @[required]
mut:
	best       []i64
	checkpoint []i64
	changed    int
	index      int
	seen       map[string]Verdict
	trace      []BranchTrial
}

enum Proposal {
	reduce
	probe
	resume
}

fn (s ChildPair) values(x i64, y i64) []BranchValue {
	return [BranchValue(s.axes[0].value(x)), BranchValue(s.axes[1].value(y))]
}

fn (mut s ChildPair) attempt(x i64, y i64, mode Proposal) bool {
	if x < s.axes[0].lo || x > s.axes[0].hi || y < s.axes[1].lo || y > s.axes[1].hi { return false }
	lower := rank(x) < rank(s.best[0]) || (x == s.best[0] && rank(y) < rank(s.best[1]))
	if !lower && mode == .reduce { return false }
	key := coord_key([x, y])
	if key !in s.seen || mode == .resume {
		draws := s.values(x, y)
		v := s.property(draws)
		s.seen[key] = v
		s.trace << BranchTrial{ phase: .shrink, draws: draws, verdict: v, accepted: lower && v == .fail }
	}
	if lower && s.seen[key] == .fail {
		s.best = [x, y]
		for i in 0 .. 2 {
			if s.best[i] != s.checkpoint[i] { s.changed |= 1 << i }
		}
		return true
	}
	return false
}

fn (s ChildPair) active_value() i64 { return s.best[s.index] }

fn (mut s ChildPair) try_value(x i64, probe bool) bool {
	if x == s.active_value() { return true }
	mode := if probe { Proposal.probe } else { Proposal.reduce }
	if s.index == 0 { return s.attempt(x, s.best[1], mode) }
	return s.attempt(s.best[0], x, mode)
}

fn (mut s ChildPair) magnitude(x i64) bool {
	if s.try_value(x, false) || (x > 0 && s.try_value(-x, false)) {
		s.offset()
		return true
	}
	return false
}

fn direction(x i64) i64 { return if x < 0 { i64(-1) } else { i64(1) } }

fn (s ChildPair) position(x i64) i64 {
	paired := math.min(-s.axes[0].lo, s.axes[0].hi)
	if math.abs(x) <= paired { return i64(rank(x)) }
	return math.abs(x) + paired
}

fn (s ChildPair) at(j i64) i64 {
	g := s.axes[0]
	paired := math.min(-g.lo, g.hi)
	if j <= 2 * paired {
		return if j % 2 == 1 { (j + 1) / 2 } else { -(j / 2) }
	}
	return if g.lo == 0 || g.hi > -g.lo { j - paired } else { paired - j }
}

enum Move {
	offset
	invert
	together
	shift
	double_step
	step
}

fn (mut s ChildPair) move(mode Move, x i64, y i64, k i64) bool {
	match mode {
		.offset, .invert {
			if k > math.min(math.abs(x), math.abs(y)) { return false }
			d := if mode == .invert { i64(-1) } else { i64(1) }
			return s.attempt(d * (x - direction(x) * k), d * (y - direction(y) * k), .reduce)
		}
		.together {
			if k > math.abs(x) { return false }
			return s.attempt(x - direction(x) * k, y - direction(x) * k, .reduce)
		}
		.shift {
			v := if k >= 63 { i64(0) } else { direction(x) * (math.abs(x) >> k) }
			return s.attempt(v, v, .reduce)
		}
		.double_step, .step {
			v := s.best[0] - direction(x) * k * if mode == .double_step { 2 } else { 1 }
			return s.attempt(v, v, .reduce)
		}
	}
}

fn (mut s ChildPair) search_move(mode Move, x i64, y i64) {
	mut k := i64(1)
	for s.move(mode, x, y, k) {
		k = if k < 5 { k + 1 } else { k * 2 }
	}
	if k <= 5 { return }
	mut a := k / 2
	for k - a > 1 {
		m := (a + k) / 2
		if s.move(mode, x, y, m) { a = m } else { k = m }
	}
}

fn (mut s ChildPair) offset() {
	x, y := s.best[0], s.best[1]
	if s.changed != 3 || x == 0 || y == 0 { return }
	s.search_move(.offset, x, y)
	if s.axes[0].lo < 0 { s.search_move(.invert, x, y) }
	s.changed = 0
	s.checkpoint = s.best.clone()
}

fn (mut s ChildPair) cut(depth int, draws []BranchValue) {
	s.trace << BranchTrial{ phase: .shrink, depth: depth, verdict: .interrupted, draws: draws }
}

fn (mut s ChildPair) deletions() {
	a := s.axes[0]
	x, y := s.best[0], s.best[1]
	donor := if y > a.hi { math.min(i64(1), a.hi) } else { y }
	s.cut(s.depth, [])
	s.cut(s.depth, [BranchValue(a.value(donor))])
	s.cut(s.depth, [BranchValue(a.value(x))])
	for _ in 0 .. 7 { s.cut(s.depth, []) }
	s.cut(s.depth, [BranchValue(a.value(donor))])
}

fn (mut s ChildPair) transfer() {
	for {
		x, y := s.best[0], s.best[1]
		if x == 0 || s.attempt(0, x + y, .reduce) { return }
		mut low, mut high := i64(0), math.abs(x)
		for high - low > 1 {
			mid := (low + high) / 2
			v := direction(x) * mid
			if s.attempt(v, x + y - v, .reduce) { high = mid } else { low = mid }
		}
		if s.best[0] == x { return }
	}
}

fn (mut s ChildPair) bump() {
	x, y := s.best[0], s.best[1]
	j := s.position(x)
	if j == 0 { return }
	if x < 0 { s.attempt(-x, -y, .reduce) }
	limit := s.axes[1].hi - s.axes[0].lo
	for a in [i64(0), s.at(j - 1)] {
		s.attempt(a, y, .reduce)
		s.attempt(a, 0, .reduce)
		mut success := false
		for k in [1, 2, 4] {
			b := s.position(y) + k
			if b <= limit && s.attempt(a, s.at(b), .reduce) {
				success = true
				break
			}
		}
		if !success {
			for k := i64(1); k <= 128 && k <= limit; k *= 2 {
				s.attempt(a, s.at(k - 1), .reduce)
				s.attempt(a, s.at(k), .reduce)
			}
			s.attempt(a, s.at(limit), .reduce)
		}
		if j == 1 { break }
	}
}

enum PairPass {
	duplicates
	trivial
	reorder
	delete
	zero
	signs
	simplify
	bisect
	offset
	transfer
	together
	bump
	bounds
	mutate
}

fn (mut s ChildPair) run_pass(pass PairPass) {
	x, y := s.best[0], s.best[1]
	match pass {
		.duplicates {
			if x == y && x != 0 {
				s.attempt(0, 0, .reduce)
				v := s.best[0]
				s.search_move(.shift, v, v)
				if s.best[0] != 0 { s.search_move(.double_step, v, v) }
				if s.best[0] != 0 { s.search_move(.step, v, v) }
			}
		}
		.trivial, .zero, .signs {
			if pass == .zero { s.attempt(0, 0, .reduce) }
			for i in 0 .. 2 {
				s.index = i
				s.try_value(0, false)
				if pass == .signs && s.best[i] < 0 { s.try_value(-s.best[i], false) }
			}
		}
		.reorder {
			if rank(y) >= rank(x) { return }
			if x <= s.axes[1].hi {
				s.attempt(y, x, .reduce)
			} else {
				// Both generator and primitive spans retry the displaced donor.
				for _ in 0 .. 2 {
					if s.attempt(y, math.min(i64(1), s.axes[1].hi), .resume) { break }
				}
			}
		}
		.delete { s.deletions() }
		.simplify {
			for i in 0 .. 2 {
				s.index = i
				simplify(mut s)
			}
		}
		.bisect {
			if s.axes[0].sign < 0 { return }
			for i in 0 .. 2 {
				s.index = i
				mut a, mut b := i64(0), s.best[i]
				for b - a > 1 {
					m := (a + b) / 2
					if s.try_value(m, false) { b = m } else { a = m }
				}
			}
		}
		.offset { s.offset() }
		.transfer { s.transfer() }
		.together { s.search_move(.together, x, y) }
		.bump { s.bump() }
		.bounds, .mutate {
			for i, anchor in [x, y] {
				s.index = i
				limit := s.axes[i].hi - s.axes[i].lo
				pos := s.position(anchor)
				if pass == .bounds {
					if pos < limit { s.try_value(s.at(pos + 1), true) }
					s.try_value(s.at(limit), true)
				} else {
					for d in 1 .. 6 {
						if pos + d <= limit { s.try_value(s.at(pos + d), true) }
						if pos >= d { s.try_value(s.at(pos - d), true) }
					}
				}
			}
		}
	}
}

fn (mut s ChildPair) passes() {
	mut order := [PairPass.duplicates, .trivial, .reorder, .delete, .zero, .signs, .simplify, .bisect,
		.offset, .transfer, .together, .bump, .bounds, .mutate]
	for {
		mut improved := []PairPass{}
		mut idle := []PairPass{}
		for pass in order {
			start := s.best.clone()
			for {
				before := s.best.clone()
				s.run_pass(pass)
				if s.best == before || pass !in [.duplicates, .trivial, .simplify, .bisect] {
					break
				}
			}
			if start != s.best { improved << pass } else { idle << pass }
		}
		if improved.len == 0 { return }
		improved << idle
		order = improved.clone()
	}
}

fn (mut s ChildPair) descend(level int) {
	if level == s.depth {
		s.passes()
		return
	}
	if level > 0 {
		for _ in 0 .. 9 { s.cut(level, []) }
	}
	s.cut(level + 1, [])
	start := s.best.clone()
	for {
		before := s.best.clone()
		s.descend(level + 1)
		if s.best == before { break }
	}
	if s.best != start {
		s.descend(level + 1)
		if level > 0 {
			for _ in 0 .. 9 { s.cut(level, []) }
		}
		s.cut(level + 1, [])
	}
}
