module hegel

import math

pub enum Kind {
	dependent
	filter
	flatmap
	list
	flags
	sample
	permutation
	subsequence
	dict
}

pub struct Series {
pub:
	kind    Kind
	low     i64
	high    i64
	minimum int
	maximum int
	divisor i64
	values  []string
}

// The mutation scheduler treats generator spans and primitive spans as
// separate groups. Choose a donor only when both domains are identical.
fn (g Series) mutate(mut rng Stream, source Event) []i64 {
	mut slots := []int{}
	mut labels := 2
	match g.kind {
		.dependent, .list, .flags, .sample { slots = []int{len: source.draws.len, init: index} }
		.flatmap { slots = []int{len: source.draws.len - 1, init: index + 1} }
		.filter {
			slots = []int{len: source.nodes.len, init: index}
			labels = 3
		}
		.permutation, .subsequence {
			slots = []int{len: source.draws.len, init: index}
			labels = 1
		}
		.dict {
			labels = 3
			which := rng.index(labels)
			slots = []int{len: source.draws.len / 2, init: index * 2 + int(which != 0)}
		}
	}
	if slots.len < 2 { return []i64{} }
	if g.kind != .dict { rng.index(labels) }
	a := rng.index(slots.len)
	b := rng.index(slots.len - 1)
	i, j := slots[a], slots[b + int(b >= a)]
	mut nodes := source.nodes.clone()
	if g.minimum != g.maximum && g.kind in [.list, .flags, .sample, .dict, .subsequence] {
		stride := if g.kind == .dict { 3 } else { 2 }
		nodes.clear()
		for idx, item in source.nodes { if idx % stride != 0 { nodes << item } }
	}
	if nodes[i].low != nodes[j].low || nodes[i].high != nodes[j].high { return []i64{} }
	x := nodes[if rng.word() >> 63 != 0 { math.min(i, j) } else { math.max(i, j) }].value
	mut values := nodes.map(it.value)
	values[i], values[j] = x, x
	return values
}

fn (g Series) continuation_probability() f64 {
	return 1 - 1 / (2 + math.min(f64(math.max(g.minimum, 5)), f64(g.maximum - g.minimum) / 2))
}

fn (g Series) event(mut rng Stream, minimal bool, prefix []i64, unsigned_domain bool) Event {
	mut nodes := []Choice{}
	mut xs := []i64{}
	positional := g.kind in [.permutation, .subsequence, .dict]
	variable := g.kind in [.list, .flags, .sample, .subsequence, .dict] && g.minimum != g.maximum
	p := g.continuation_probability()
	mut remaining := []int{len: g.values.len, init: index}
	mut count := match g.kind {
		.filter, .dependent { 3 }
		.flatmap { 1 }
		.permutation { g.values.len }
		.dict { g.maximum * 2 }
		else { g.maximum }
	}
	mut verdict := Verdict.pass
	stride := if g.kind == .dict { 2 } else { 1 }
	for i := 0; i <= count; i++ {
		if positional && remaining.len == 0 && i % stride == 0 { break }
		if variable && i % stride == 0 {
			forced := i / stride < g.minimum || i == count
			more := if prefix.len > 0 {
				i < prefix.len
			} else if forced {
				i < count
			} else {
				!minimal && (rng.word() & 255) >= u64(math.clamp(256 * (1 - p), 1, 255))
			}
			nodes << Choice{ flag: true, value: i64(more), p: p, forced: forced }
			if !more { break }
		}
		if i == count { break }
		mut lo, mut hi := g.low, g.high
		flag := g.kind == .flags || (g.kind == .flatmap && i > 0) || (g.kind == .dict && i % 2 == 1)
		if flag {
			lo = 0
			hi = 1
		} else if positional {
			lo = 0
			hi = remaining.len - 1
		} else if g.kind == .dependent && i == 2 {
			lo = math.min(xs[0], xs[1])
			hi = math.max(xs[0], xs[1])
		}
		mut x := if unsigned_domain { lo } else { math.max(lo, math.min(hi, i64(0))) }
		if i < prefix.len {
			if prefix[i] >= lo && prefix[i] <= hi { x = prefix[i] }
		} else if !minimal {
			x = if unsigned_domain {
				ordered(rng.unsigned(unorder(lo), unorder(hi)))
			} else if flag {
				i64(rng.coin(0.5))
			} else {
				rng.integer(lo, hi)
			}
		}
		nodes << Choice{ low: lo, high: hi, value: x, flag: flag, p: 0.5 }
		if positional && !flag {
			xs << i64(remaining[int(x)])
			remaining.delete(int(x))
		} else {
			xs << x
		}
		if g.kind == .flatmap && i == 0 { count = 1 + int(x) }
		if g.kind == .filter {
			if x % g.divisor != 0 {
				xs = [x]
				break
			}
			if i == 2 {
				verdict = .interrupted
				xs.clear()
			}
		}
	}
	if g.kind == .subsequence { xs.sort() }
	return Event{ draws: xs, nodes: nodes, verdict: verdict }
}

pub fn (g Series) generate(s Settings) !Report {
	return g.generate_series(s, false)
}

fn (g Series) generate_series(s Settings, unsigned_domain bool) !Report {
	return g.run_series(s, unsigned_domain, fn (_ []i64) Verdict { return .pass })!
}

fn (g Series) run_series(s Settings, unsigned_domain bool, property ListProperty) !Report {
	if s.budget < 1 || g.minimum < 0 || g.minimum > g.maximum || g.maximum > 1024 || g.values.len > 1024 || g.low > g.high {
		return error('invalid range')
	}
	if g.kind == .filter && g.divisor <= 0 { return error('invalid divisor') }
	if g.kind == .flatmap && (g.low < 0 || g.high > 1024) { return error('invalid count') }
	if g.kind == .sample && g.values.len == 0 { return error('empty population') }
	mut root_rng := root(s.seed)
	mut trace := []Event{}
	mut seen := map[string]bool{}
	mut source := Event{}
	mut left := 0
	mut valid, mut bad := 0, 0
	for valid < s.budget {
		mut prefix := []i64{}
		for left > 0 {
			left--
			candidate := g.mutate(mut root_rng, source)
			if candidate.len == 0 { continue }
			if candidate.map(it.str()).join(',') !in seen {
				prefix = candidate.clone()
				break
			}
		}
		minimal := s.budget > 1 && valid + bad == 0
		mut rng := if minimal { Stream{} } else { root_rng.spawn_case() }
		draw := g.event(mut rng, minimal, prefix, unsigned_domain)
		e := if g.kind == .list { Event{ ...draw, verdict: property(draw.draws) } } else { draw }
		trace << e
		if e.verdict == .fail {
			mut reducer := ListReducer{ g: g, property: property, rng: root_rng, best: e.draws.clone(), checkpoint: e.draws.clone(), trace: trace }
			return reducer.shrink()!
		}
		if e.verdict in [.interrupted, .reject] {
			bad++
			if valid < 10 && bad >= 50 && !s.suppress_filter {
				return Report{ status: .health_check, trace: trace }
			}
			if bad > 458 + 100 * valid {
				return Report{ status: if valid > 0 { Status.pass } else { Status.unsatisfiable }, trace: trace }
			}
		} else {
			valid++
			if e.nodes.len == 0 { break }
		}
		mut vals := e.nodes.map(it.value)
		if g.minimum != g.maximum && g.kind in [.list, .flags, .sample, .dict, .subsequence] {
			stride := if g.kind == .dict { 3 } else { 2 }
			vals.clear()
			for i, item in e.nodes { if i % stride != 0 { vals << item.value } }
		}
		seen[vals.map(it.str()).join(',')] = true
		if e.verdict == .pass && valid >= 10 && prefix.len == 0 && vals.len >= 2 && !(g.kind == .flatmap && vals.len == 2) && !(g.kind == .dict && vals.len == 2) {
			source = e
			left = 5
		}
	}
	return Report{ trace: trace }
}
