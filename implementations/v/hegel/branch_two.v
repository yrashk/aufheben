module hegel

import math.big

// Search relative to the legal value closest to zero so wide offsets
// don't change the order of probes or require machine-sized endpoints.
struct Axis {
	origin big.Integer
	sign   i64
	lo     i64
	hi     i64
}

fn axis(g WideIntegers) !Axis {
	o := clipped(big.zero_int, g.low, g.high)
	if g.high - g.low > big.integer_from_i64(i64(1) << 60) {
		return error('pair distance too large')
	}
	if g.high < big.zero_int {
		return Axis{o, -1, 0, (o - g.low).str().i64()}
	}
	return Axis{o, 1, (g.low - o).str().i64(), (g.high - o).str().i64()}
}

fn (a Axis) value(d i64) big.Integer {
	return a.origin + big.integer_from_i64(a.sign * d)
}

fn (a Axis) distance(x big.Integer) i64 {
	return (x - a.origin).str().i64() * a.sign
}

struct Siblings {
	axes []Axis
	// Indices in callback order, visited in child creation order.
	order    []int
	property BranchProperty @[required]
mut:
	best  []i64
	cache map[string]Verdict
	trace []BranchTrial
}

fn (s Siblings) values(pair []i64) []BranchValue {
	return [BranchValue(s.axes[0].value(pair[0])), BranchValue(s.axes[1].value(pair[1]))]
}

fn (mut s Siblings) cut(depth int, consumed int) {
	s.trace << BranchTrial{ phase: .shrink, verdict: .interrupted, depth: depth, draws: s.values(s.best)[..consumed].clone() }
}

fn (mut s Siblings) structural(first bool) {
	i, j := s.order[0], s.order[1]
	a, b := s.axes[i], s.axes[j]
	x, y := a.value(s.best[i]), b.value(s.best[j])
	mut prefix := y
	low, high := if a.sign > 0 {
		a.value(a.lo), a.value(a.hi)
	} else {
		a.value(a.hi), a.value(a.lo)
	}
	if first && (y < low || y > high) {
		prefix = if s.best[j] == 0 || a.lo == a.hi {
			a.origin
		} else {
			a.value(if a.hi > 0 { i64(1) } else { i64(-1) })
		}
	}
	mut known := false
	for k, _ in s.cache {
		if a.value(k.split(',')[i].i64()) == prefix {
			known = true
			break
		}
	}
	if !known {
		s.cut(1, 0)
		s.cut(1, 0)
	}
	if x == y { s.cut(2, 0) }
	s.cut(2, 0)
	s.cut(2, i)
	s.cut(2, j)
}

fn (mut s Siblings) descend() {
	for i in s.order {
		a := s.axes[i]
		current := s.best.clone()
		axes := s.axes
		property := s.property
		mut scalar := Reducer{
			low:    a.lo
			high:   a.hi
			sign:   a.sign
			best:   current[i]
			runner: Runner{
				property: fn [i, current, axes, property] (offset i64) Verdict {
					mut pair := [BranchValue(axes[0].value(current[0])),
						BranchValue(axes[1].value(current[1]))]
					pair[i] = axes[i].origin + big.integer_from_i64(offset)
					return property(pair)
				}
			}
		}
		// Only reuse a verdict when the untouched sibling also agrees.
		for key, v in s.cache {
			coords := key.split(',')
			if coords[1 - i].i64() == current[1 - i] { scalar.seen[coords[i].i64()] = v == .fail }
		}
		scalar.descend(1, 1)
		for e in scalar.runner.trace {
			if e.verdict == .interrupted {
				s.cut(2, i)
				continue
			}
			mut pair := current.clone()
			pair[i] = e.draws[0] * a.sign
			s.cache[coord_key(pair)] = e.verdict
			s.trace << BranchTrial{ phase: .shrink, verdict: e.verdict, accepted: e.accepted, draws: s.values(pair) }
		}
		s.best[i] = scalar.best
	}
}

fn coord_key(pair []i64) string {
	return '${pair[0]},${pair[1]}'
}

fn (p BranchPlan) reduce_two(draws []BranchValue, property BranchProperty, mut trace []BranchTrial) ![]BranchValue {
	depth := p.steps.len - 2
	if depth < 1 { return error('expected child integers') }
	mut axes := []Axis{}
	mut coords := []i64{}
	for i, step in p.steps[depth..] {
		if step.op != .integer { return error('expected integer pair') }
		a := axis(step.bounds)!
		axes << a
		coords << a.distance(draws[i] as big.Integer)
	}
	if depth == 2 && p.steps[1].source == 0 && p.steps[0].op == .branch && p.steps[1].op == .branch && p.steps[2].source + p.steps[3].source == 3 {
		i := p.steps[2].source - 1
		mut s := Siblings{ axes: axes, order: [i, 1 - i], best: coords.clone(), property: property }
		s.cache[coord_key(coords)] = .fail
		s.structural(true)
		for {
			before := s.best.clone()
			s.descend()
			if s.best == before { break }
		}
		if s.best != coords {
			s.descend()
			s.structural(false)
		}
		trace << s.trace
		return s.values(s.best)
	}
	for i, step in p.steps[..depth] {
		if step.op != .branch || step.source != i { return error('expected a nested pair') }
	}
	if p.steps[depth].source != depth || p.steps.last().source != depth {
		return error('expected one child')
	}
	a, b := axes[0], axes[1]
	if a.origin != b.origin || a.sign != b.sign || a.lo != b.lo || (a.hi != b.hi && (a.lo != 0 || a.origin != big.zero_int || a.sign < 0)) {
		return error('incompatible pair bounds')
	}
	mut s := ChildPair{ axes: axes, depth: depth, property: property, best: coords, checkpoint: coords.clone() }
	s.seen[coord_key(coords)] = .fail
	s.descend(0)
	trace << s.trace
	return s.values(s.best[0], s.best[1])
}
