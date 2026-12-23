module hegel

import math

// Each complete binary branch adds exactly two children. The smoothed
// arity estimate therefore remains two, including after retries.
struct TreeProfile {
	boundary  int
	middle    f64
	reachable f64
}

fn tree_profile(target int, depth int, tail f64) TreeProfile {
	if depth == 0 { return TreeProfile{0, tail, 1} }
	grow := 0.95
	mut low := (1.0 - tail) / (1.0 - 2 * tail)
	mut high := (1.0 - grow) + grow * 2 * low
	mut boundary := 0
	for high < target && boundary < depth {
		next := (1.0 - grow) + grow * 2 * high
		if next - high < 1e-9 { break }
		low, high = high, next
		boundary++
	}
	if high <= target { return TreeProfile{boundary, grow, high} }
	if low >= target { return TreeProfile{boundary, tail, low} }
	return TreeProfile{boundary, tail + (grow - tail) * ((target - low) / (high - low)), f64(target)}
}

struct TreeAttempt {
	g       Shape
	tail    f64
	profile TreeProfile
mut:
	used int
}

fn (mut c CompositeCase) tree_flag(p f64, forced bool) bool {
	slot := c.open_span('bool')
	defer { c.groups['bool'][slot].end = c.nodes.len }
	return c.flag(p, forced, false, false)
}

fn (mut c CompositeCase) tree_target(maximum int) int {
	if maximum < 2 || !c.tree_flag(0.75, false) { return 1 }
	slot := c.open_span('int')
	mut x := 2
	if c.nodes.len < c.prefix.len {
		n := c.prefix[c.nodes.len]
		x = if !n.flag && n.value >= 2 && n.value <= maximum {
			int(n.value)
		} else {
			math.min(3, maximum)
		}
	} else if !c.minimal {
		x = int(c.child.between(2, u64(maximum)))
	}
	c.nodes << Choice{ low: 2, high: maximum, value: x }
	c.groups['int'][slot].end = c.nodes.len
	return x
}

// Exceeding the leaf limit unwinds open spans. The abandoned choices
// remain in the tape, so the next attempt starts at the same offset on replay.
fn (mut a TreeAttempt) subtree(mut c CompositeCase, level int) ?Value {
	p := if level >= a.g.depth {
		0.0
	} else if level < a.profile.boundary {
		0.95
	} else if level == a.profile.boundary {
		a.profile.middle
	} else {
		a.tail
	}
	if !c.tree_flag(p, p == 0) {
		if a.used >= a.g.leaves { return none }
		a.used++
		return c.draw(Shape{ low: a.g.low, high: a.g.high })
	}
	pair := c.open_span('pair')
	defer { c.groups['pair'][pair].end = c.nodes.len }
	mut children := []Value{}
	for _ in 0 .. 2 {
		slot := c.open_span('tree')
		defer { c.groups['tree'][slot].end = c.nodes.len }
		children << a.subtree(mut c, level + 1)?
	}
	return Value{ kind: .tuple, items: children }
}

fn (mut c CompositeCase) tree(g Shape) Value {
	target := c.tree_target(g.leaves)
	mut retries := 0
	for attempt in 0 .. 9 {
		effective := math.max(1, target >> attempt)
		tail := 1.0 / (2 * (2 + attempt) - 1)
		mut state := TreeAttempt{ g: g, tail: tail, profile: tree_profile(effective, g.depth, tail) }
		draw := state.subtree(mut c, 0) or { continue }
		forced := retries >= 2
		mut retry := false
		if !forced {
			if c.nodes.len < c.prefix.len {
				entry := c.prefix[c.nodes.len]
				retry = !entry.flag || entry.value != 0
			} else if !c.minimal {
				retry = state.used * 2 < effective && effective <= 2 * tree_profile(effective, g.depth, 0).reachable
			}
		}
		slot := c.open_span('bool')
		c.nodes << Choice{ flag: true, p: 0.5, forced: forced, value: i64(retry) }
		c.groups['bool'][slot].end = c.nodes.len
		if !retry { return draw }
		retries++
	}
	c.stopped = true
	return Value{}
}

pub fn (g Shape) replay_tree(blob string) !CompositionTrial {
	if g.kind != .tree { return error('expected tree') }
	g.validate_shape(0)!
	mut r := reader(payload(blob)!)!
	mut prefix := []Choice{}
	mut other := map[int]bool{}
	for r.left > 0 {
		start := r.pos
		n := r.next() or {
			// An incompatible but well-formed choice may occupy a forced slot.
			r.pos = record_end(r.data, start, 0)!
			other[prefix.len] = true
			Choice{}
		}
		prefix << n
	}
	mut c := CompositeCase{ minimal: true, prefix: prefix }
	value := c.draw(g)
	if c.stopped { return error('tree retries exhausted') }
	for i, n in c.nodes {
		if n.forced { continue }
		if i >= prefix.len || i in other || prefix[i].flag != n.flag || prefix[i].value != n.value {
			return error('incompatible tree tape')
		}
	}
	return CompositionTrial{ draw: value, choices: c.nodes }
}
