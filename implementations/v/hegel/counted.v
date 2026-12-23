module hegel

import math
import math.bits

// A counted failure depends on the length. Elements remain observable
// choices, including during unsuccessful and interrupted shrink attempts.
pub type CountProperty = fn (i64) Verdict

struct CountSearch {
	spec     Counted
	total    bool
	property CountProperty @[required]
mut:
	rng     Stream
	trace   []Event
	initial []i64
	best    []i64
	seen    map[string]bool
	history [][]i64
}

fn (g Counted) limit(n i64) i64 {
	return if g.sized && n > 0 { g.high / n } else { g.high }
}

fn count_key(xs []i64) string {
	return xs.map(it.str()).join(',')
}

fn count_zeros(n int) []i64 {
	mut xs := []i64{len: n + 1}
	xs[0] = n
	return xs
}

fn changed(xs []i64, i int, v i64) []i64 {
	mut result := xs.clone()
	result[i] = v
	return result
}

// Generate missing suffix choices only within the supplied allowance.
fn (mut d CountSearch) trial(prefix []i64, extra int, minimal bool, phase Phase, eligible bool) Event {
	mut child := if extra > 0 && !minimal { d.rng.spawn_case() } else { Stream{} }
	n := if prefix.len > 0 {
		prefix[0]
	} else if minimal {
		i64(0)
	} else {
		child.integer(0, d.spec.high)
	}
	bound := d.spec.limit(n)
	mut xs := [n]
	mut nodes := [Choice{ value: n, high: d.spec.high }]
	for i in 1 .. math.min(int(n) + 1, prefix.len + extra) {
		// Copying a larger count can tighten the old element range.
		// An invalid prefix choice uses the first legal nonzero value.
		x := if i >= prefix.len {
			child.integer(0, bound)
		} else if prefix[i] > bound {
			math.min(i64(1), bound)
		} else {
			prefix[i]
		}
		xs << x
		nodes << Choice{ value: x, high: bound }
	}
	mut metric := n
	if d.total {
		metric = 0
		for reading in xs[1..] { metric += reading }
	}
	v := if xs.len == n + 1 { d.property(metric) } else { Verdict.interrupted }
	e := Event{ phase: phase, draws: xs, nodes: nodes, verdict: v, accepted: eligible && v == .fail }
	d.trace << e
	return e
}

pub fn (g Counted) check(s Settings, property CountProperty) !Report {
	return g.check_mode(s, property, false, true)
}

// Evaluate the reading total and keep the original failing packet.
pub fn (g Counted) check_total(s Settings, property CountProperty) !Report {
	if g.high < 1 || g.high > 10 || s.budget > 24 { return error('invalid total settings') }
	return g.check_mode(s, property, true, false)
}

// A total predicate known to fail at zero can reuse the empty-packet search.
pub fn (g Counted) check_empty_total(s Settings, property CountProperty) !Report {
	if g.high > 65 || (s.budget == 1 && g.high > 10) {
		return error('unsupported total reduction')
	}
	return g.check_mode(s, property, true, true)
}

// Shrink a positive total only when its first reading can stand alone.
pub fn (g Counted) check_unit_total(s Settings, property CountProperty) !Report {
	if g.high < 1 || g.high > 10 { return error('invalid unit settings') }
	return g.check_mode(s, property, true, true)
}

fn (g Counted) check_mode(s Settings, property CountProperty, total bool, shrink bool) !Report {
	if g.low != 0 || g.high < 0 || g.high > 1024 || s.budget < 1 {
		return error('invalid count settings')
	}
	mut d := CountSearch{ spec: g, total: total, property: property, rng: root(s.seed) }
	mut seen := map[string]bool{}
	mut source := Event{}
	mut left, mut valid, mut bad := 0, 0, 0
	// Every direct integer offers two span labels. A copied count
	// truncates the tape or triggers more draws from the new child.
	copies := Series{ kind: .list }
	for valid < s.budget {
		mut prefix := []i64{}
		for left > 0 {
			left--
			next := copies.mutate(mut d.rng, source)
			if next.len > 0 && count_key(next) !in seen {
				prefix = next.clone()
				break
			}
		}
		e := d.trial(prefix, 1025, d.trace.len == 0 && s.budget > 1, .generate, false)
		seen[count_key(e.draws)] = true
		if e.verdict == .fail {
			d.initial = e.draws.clone()
			d.best = e.draws.clone()
			checks := if shrink { 5 } else { 4 }
			for _ in 0 .. checks {
				if d.trial(d.initial, 0, false, .unreported, false).verdict != .fail {
					return error('unstable counted property')
				}
			}
			if shrink { d.reduce()! }
			last := d.trial(d.best, 0, false, .final, false)
			if last.verdict != .fail { return error('unstable counted minimum') }
			return Report{ status: .fail, trace: d.trace, blob: encode(last.nodes)! }
		}
		if e.verdict == .pass {
			valid++
			if valid >= 10 && prefix.len == 0 && e.nodes.len > 1 {
				source = e
				left = 5
			}
		} else {
			bad++
			if valid < 10 && bad >= 50 && !s.suppress_filter {
				return Report{ status: .health_check, trace: d.trace }
			}
			if bad > 458 + 100 * valid { break }
		}
	}
	return Report{ status: if valid == 0 { Status.unsatisfiable } else { Status.pass }, trace: d.trace }
}

fn (mut d CountSearch) probe(xs []i64, extra int, eligible bool) Event {
	e := d.trial(xs, extra, false, .shrink, eligible)
	// Coarse alternatives can improve the counterexample without
	// receiving an accepted flag in the observed event.
	if e.verdict == .fail {
		for i, x in e.draws {
			if x == d.best[i] { continue }
			if x < d.best[i] { d.best = e.draws.clone() }
			break
		}
	}
	return e
}

fn (mut d CountSearch) mark(xs []i64) bool {
	key := count_key(xs)
	if key in d.seen { return false }
	d.seen[key] = true
	d.history << xs.clone()
	return true
}

fn (mut d CountSearch) attempt(xs []i64, adopt bool) {
	if d.mark(xs) { d.probe(xs, 0, adopt) }
}

fn (mut d CountSearch) reduce() ! {
	n := int(d.initial[0])
	hi := int(d.spec.high)
	if n > 10 {
		for i, x in d.initial {
			if x > 0 && x <= 10 { d.probe(changed(d.initial, i, 0), 0, false) }
		}
		mut xs := d.initial.clone()
		for v in d.initial {
			if v == 0 || xs.filter(it == v).len < 2 { continue }
			if v == n { break }
			xs = xs.map(if it == v { i64(0) } else { it })
			d.probe(xs, 0, true)
		}
	}
	if n == 0 || d.probe([i64(0)], 0, n > 10).verdict == .fail {
		for _ in 0 .. 1 + int(n > 10) {
			if hi > 0 { d.probe([i64(1)], 16, false) }
			if hi > 1 { d.probe([d.spec.high], 16, false) }
			for _ in 0 .. 6 {
				for k in 2 .. math.min(6, hi) {
					if k != n { d.probe([i64(k)], 0, false) }
				}
			}
		}
		return
	}
	if d.total && d.initial[1] == 0 { return error('unit reduction requires a positive first reading') }
	if hi > 10 { return error('positive minimum requires maximum ten or less') }
	mut k := 1
	for ; k < n; k++ {
		prefix := changed(d.initial[..k + 1], 0, k)
		d.mark(prefix)
		if d.probe(prefix, 0, true).verdict == .fail { break }
		for _ in 0 .. 3 {
			e := d.probe([i64(k)], 16, false)
			d.mark(e.draws)
		}
	}
	a := d.initial[1]
	if k == 1 {
		d.mark([i64(1), a])
		if a != 0 { d.probe([i64(1), 0], 0, false) }
		if d.total && a > 1 {
			if a != n {
				for _ in 0 .. 2 { d.probe([a], 0, false) }
			}
			d.attempt([i64(1), 1], true)
		}
	} else if k == 2 {
		b := d.initial[2]
		if a != 0 { d.probe([i64(2), 0, b], 0, false) }
		if b != 0 { d.probe([i64(2), a, 0], 0, false) }
		if a == 2 { d.attempt([i64(1), 1], false) }
		if a * b != 0 { d.probe([i64(2), 0, 0], 0, true) }
		bound := d.spec.limit(2)
		for v in [i64(0), 1, 2, 4, 3, 7, 8, bound] {
			if v <= bound { d.attempt([i64(1), v], false) }
		}
		d.mark([i64(2), a, 0])
		d.mark([i64(2), 0, b])
	} else {
		d.groups(k)
	}
	d.sweep(k)
}

// Simplify equal values together. Repeated counts can move along with
// their elements and change how much of the tape the callback consumes.
fn (mut d CountSearch) groups(k int) {
	bound := d.spec.limit(k)
	d.mark(d.initial)
	mut xs := changed(d.initial[..k + 1], 0, k)
	for i in 1 .. k + 1 { d.attempt(changed(xs, i, 0), false) }
	for {
		before := xs.clone()
		for i, v in before {
			if (i > 0 && v == k) || v == 0 || xs.filter(it == v).len < 2 { continue }
			if v == k {
				for n in [k / 2, k - 2, k - 1] {
					d.attempt(xs[..n + 1].map(if it == k { i64(n) } else { it }), false)
				}
			}
			if xs[1..].filter(it == v).len >= 2 {
				for j in 1 .. xs.len { if xs[j] == v { xs[j] = 0 } }
				d.attempt(xs, true)
			}
		}
		if xs == before { break }
	}
	for i in 1 .. k + 1 {
		xs[i] = 0
		d.attempt(xs, true)
	}
	for i in math.max(1, k - 8) .. k {
		prefix := count_zeros(k - 1)[..i + 1]
		if !d.history.any(it.len >= prefix.len && it[..prefix.len] == prefix) {
			d.attempt(prefix, false)
		}
	}
	masked := k - (1 << (bits.len_32(u32(k)) - 1))
	for n in [1, masked, k / 2, k / 3, k / 5, k / 7, k / 10, k - 2, k - 1] {
		if n > 0 { d.attempt(count_zeros(n), false) }
	}
	for i in 0 .. math.min(8, k) {
		for n := k / 2; n < k; n = math.max(n + 1, (k + n) / 2) {
			if i == 0 {
				d.attempt(count_zeros(n), false)
			} else if i <= n && k - n <= bound {
				d.attempt(changed(count_zeros(n), i, k - n), false)
			}
		}
	}
	for i in 1 .. math.min(4, k) {
		for v in [i64(2), 4, 3, 7, 8, bound] {
			if v <= bound { d.attempt(changed(count_zeros(k - 1), i, v), false) }
		}
	}
}

fn (mut d CountSearch) elements(k int, values []i64, extra int) {
	for i in 1 .. k + 1 {
		for v in values {
			xs := changed(count_zeros(k), i, v)
			if d.mark(xs) { d.probe(xs, extra, false) }
		}
	}
}

fn (mut d CountSearch) sweep(k int) {
	hi := int(d.spec.high)
	bound := d.spec.limit(k)
	base := d.best.clone()
	floor := base[1]
	improved := d.initial[1..k + 1] != base[1..]
	small := []i64{len: math.min(5, int(bound - floor)), init: floor + index + 1}
	for _ in 0 .. 1 + int(improved) {
		if k < hi { d.probe(changed(base, 0, k + 1), 16, false) }
		if k + 1 < hi { d.probe(changed(base, 0, hi), 16, false) }
		d.elements(k, [math.min(floor + 1, bound), bound], 16)
		for _ in 0 .. 6 {
			for delta in 1 .. 6 {
				n := k + delta
				if n <= hi {
					if delta > 1 && n != hi && (n != d.initial[0] || improved) {
						d.probe(changed(base, 0, n), 0, false)
					}
					if d.spec.limit(n) != bound {
						for _ in 0 .. 5 { d.probe([i64(n)], k, false) }
					}
				}
				if k >= 3 && k > delta { d.attempt(count_zeros(k - delta), false) }
			}
			d.elements(k, small, 0)
		}
	}
}
