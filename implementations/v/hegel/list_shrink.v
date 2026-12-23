module hegel

import math

enum ListMode {
	reduce
	inspect
	probe
	continuation
}

struct ListReducer {
	g        Series
	property ListProperty @[required]
mut:
	rng          Stream
	best         []i64
	checkpoint   []i64
	changed      map[int]bool
	seen         map[string]Verdict
	complete     map[string]bool
	partial      map[string]bool
	trace        []Event
	index        int
	improvements int
}

fn (g Series) list_nodes(xs []i64) []Choice {
	mut nodes := []Choice{}
	fixed := g.minimum == g.maximum
	p := g.continuation_probability()
	for i, x in xs {
		if !fixed { nodes << Choice{ flag: true, p: p, value: 1, forced: i < g.minimum } }
		nodes << Choice{ low: g.low, high: g.high, value: x }
	}
	if !fixed { nodes << Choice{ flag: true, p: p, forced: xs.len == g.maximum } }
	return nodes
}

fn shorter_list(xs []i64, ys []i64) bool {
	if xs.len != ys.len { return xs.len < ys.len }
	for i, x in xs { if x != ys[i] { return x < ys[i] } }
	return false
}

fn (mut s ListReducer) remember(nodes []Choice) {
	for i in 0 .. nodes.len + 1 { s.complete[choice_key(nodes[..i])] = true }
}

fn (mut s ListReducer) attempt(xs []i64, mode ListMode) bool {
	if s.improvements >= 500 || xs.len < s.g.minimum || xs.len > s.g.maximum { return false }
	better := shorter_list(xs, s.best)
	if !better && mode == .reduce { return false }
	key := xs.str()
	if key !in s.seen || mode == .continuation {
		if mode == .probe {
			// A fresh probe reserves a child stream even when all choices are supplied.
			for _ in 0 .. 4 { s.rng.word() }
		}
		verdict := s.property(xs)
		s.seen[key] = verdict
		nodes := s.g.list_nodes(xs)
		s.remember(nodes)
		s.trace << Event{ phase: .shrink, draws: xs.clone(), nodes: nodes, verdict: verdict, accepted: better && mode != .inspect && verdict == .fail }
	}
	if !better || mode == .inspect || s.seen[key] != .fail { return false }
	s.improvements++
	s.best = xs.clone()
	if xs.len != s.checkpoint.len {
		s.changed.clear()
	} else {
		for i, x in xs { if s.checkpoint[i] != x { s.changed[i] = true } }
	}
	return true
}

fn (mut s ListReducer) replace(i int, x i64, mode ListMode) bool {
	if x == s.best[i] { return true }
	if x < 0 || x > s.g.high { return false }
	mut xs := s.best.clone()
	xs[i] = x
	return s.attempt(xs, mode)
}

// Longer interrupted paths predict strict prefixes, but repeating the same
// exhausted tape can still invoke the callback.
fn (mut s ListReducer) interrupt(nodes []Choice, probe bool) {
	if s.improvements >= 500 { return }
	key := choice_key(nodes)
	if !probe && key in s.partial { return }
	for i in 0 .. nodes.len { s.partial[choice_key(nodes[..i])] = true }
	if probe || key !in s.complete {
		s.trace << Event{ phase: .shrink, verdict: .interrupted, nodes: nodes.clone() }
	}
}

fn (mut s ListReducer) raw(tape []i64) {
	mut xs := []i64{}
	for i, x in tape {
		if i % 2 == 1 {
			xs << x
		} else if x == 0 && xs.len >= s.g.minimum {
			s.attempt(xs, .reduce)
			return
		}
	}
	mut partial := s.g.list_nodes(xs)
	partial.delete_last()
	if tape.len % 2 == 1 {
		partial << Choice{ flag: true, value: 1, p: s.g.continuation_probability(), forced: xs.len < s.g.minimum }
	}
	s.interrupt(partial, false)
}

fn (mut s ListReducer) delete_spans() {
	for {
		old := s.best.clone()
		mut k := 0
		mut last := -1
		for k < 2 * s.best.len {
			i := k / 2
			mut xs := s.best.clone()
			xs.delete(i)
			if s.best.len == s.g.minimum && last != i {
				last = i
				s.raw(s.g.list_nodes(xs).map(it.value))
			} else {
				s.attempt(xs, .reduce)
			}
			k++
		}
		if old == s.best { break }
	}
}

struct ListCut {
	start int
	end   int
}

fn repeated_windows(nodes []Choice) []ListCut {
	mut cuts := []ListCut{}
	for width := 4; width >= 1; width-- {
		mut previous := map[string]int{}
		for i := 0; i + width <= nodes.len; i++ {
			window := nodes[i..i + width]
			key := choice_key(window)
			if key in previous {
				j := previous[key]
				cut := ListCut{j, i}
				if i - j >= 2 && nodes[j..j + width] == window && cut !in cuts { cuts << cut }
			}
			previous[key] = i
		}
	}
	cuts.sort_with_compare(fn (a &ListCut, b &ListCut) int {
		if a.start == b.start { return b.end - a.end }
		return b.start - a.start
	})
	return cuts
}

fn (mut s ListReducer) chunks() {
	tape := s.g.list_nodes(s.best).map(it.value)
	n := tape.len
	for k := math.min(5, n - 1); k > 0; k-- {
		for i in 0 .. n - k + 1 {
			mut xs := tape.clone()
			xs.delete_many(i, k)
			s.raw(xs)
		}
	}
	for k := math.min(8, n - 1); k > 0; k-- {
		for i := n - k - 1; i >= 0; i-- {
			mut xs := tape.clone()
			xs.delete_many(i, k)
			s.raw(xs)
			if i > 0 && tape[i - 1] != 0 {
				xs[i - 1]--
				s.raw(xs)
			}
		}
	}
	for cut in repeated_windows(s.g.list_nodes(s.best)) {
		mut xs := s.g.list_nodes(s.best).map(it.value)
		if cut.end <= xs.len {
			xs.delete_many(cut.start, cut.end - cut.start)
			s.raw(xs)
		}
	}
	current := s.g.list_nodes(s.best).map(it.value)
	for k := current.len; k > 0; k /= 2 {
		mut i := 0
		for i + k <= current.len {
			if current[i] == 0 {
				i++
				continue
			}
			first_flag := i + i % 2
			if (first_flag >= 2 * s.g.minimum || first_flag >= i + k) && (i + k < current.len || s.best.len < s.g.maximum) {
				mut xs := current.clone()
				for j in i .. i + k { xs[j] = 0 }
				s.raw(xs)
			}
			i += k
		}
	}
}

enum ListMove {
	zero
	shift
	step
	double_step
	subtract
}

fn (mut s ListReducer) group_step(places []int, base []i64, mode ListMove, k i64) bool {
	mut xs := s.best.clone()
	for i in places {
		v := match mode {
			.shift {
				if k >= 63 { i64(0) } else { base[i] >> k }
			}
			.step { s.best[i] - k }
			.double_step {
				if k > s.best[i] / 2 { return false }
				s.best[i] - 2 * k
			}
			.subtract { base[i] - k }
			.zero { i64(0) }
		}
		if v < 0 { return false }
		xs[i] = v
	}
	return s.attempt(xs, .reduce)
}

fn (mut s ListReducer) group_search(places []int, mode ListMove) {
	base := s.best.clone()
	mut k := i64(1)
	for s.group_step(places, base, mode, k) {
		if k > max_i64 / 2 { return }
		k = if k < 5 { k + 1 } else { k * 2 }
	}
	if k <= 5 { return }
	mut a := k / 2
	for k - a > 1 {
		mid := a + (k - a) / 2
		if s.group_step(places, base, mode, mid) { a = mid } else { k = mid }
	}
}

fn (mut s ListReducer) lower_offset() {
	mut active := []int{}
	for i, x in s.best { if x != 0 && i in s.changed { active << i } }
	if active.len > 1 {
		s.group_search(active, .subtract)
		s.changed.clear()
		s.checkpoint = s.best.clone()
	}
}

fn (mut s ListReducer) reduce_group(places []int) {
	s.group_step(places, s.best, .zero, 0)
	s.group_search(places, .shift)
	if s.best[places[0]] != 0 { s.group_search(places, .double_step) }
	if s.best[places[0]] != 0 { s.group_search(places, .step) }
}

fn (mut s ListReducer) duplicates() {
	if s.best.len <= 1 { return }
	if s.g.minimum == 0 { s.attempt([]i64{}, .reduce) }
	for {
		snapshot := s.best.clone()
		mut groups := map[i64][]int{}
		for i, x in snapshot { groups[x] << i }
		for value, places in groups {
			if value == 0 || places.len == 1 { continue }
			s.reduce_group(places)
			if places.len >= 3 && places.len <= 8 {
				for skip in places {
					if places.any(s.best[it] != value) { break }
					s.reduce_group(places.filter(it != skip))
				}
			}
		}
		if s.best == snapshot { break }
	}
}

fn (s ListReducer) active_value() i64 { return s.best[s.index] }

fn (mut s ListReducer) magnitude(x i64) bool {
	if !s.replace(s.index, x, .reduce) { return false }
	s.lower_offset()
	return true
}

fn (mut s ListReducer) try_value(x i64, probe bool) bool {
	return s.replace(s.index, x, if probe { ListMode.inspect } else { ListMode.reduce })
}

fn (mut s ListReducer) binary_pass(bisect bool) {
	for {
		old := s.best.clone()
		for i in 0 .. s.best.len {
			if bisect {
				mut a := i64(0)
				mut b := s.best[i]
				for b - a > 1 {
					mid := a + (b - a) / 2
					if s.replace(i, mid, .reduce) { b = mid } else { a = mid }
				}
			} else {
				s.index = i
				simplify(mut s)
			}
		}
		if old == s.best { break }
	}
}

fn (mut s ListReducer) two(i int, x i64, j int, y i64) bool {
	mut xs := s.best.clone()
	xs[i] = x
	xs[j] = y
	return s.attempt(xs, .reduce)
}

fn (mut s ListReducer) transfer() {
	n := s.best.len
	for {
		start := s.best.clone()
		for gap in 1 .. math.min(n, 8) {
			for i := n - gap - 1; i >= 0; i-- {
				j := i + gap
				total := s.best[i] + s.best[j]
				mut left := i64(0)
				mut right_bound := s.best[i]
				if total <= s.g.high && s.two(i, 0, j, total) { continue }
				for right_bound - left > 1 {
					mid := left + (right_bound - left) / 2
					if total - mid <= s.g.high && s.two(i, mid, j, total - mid) {
						right_bound = mid
					} else {
						left = mid
					}
				}
			}
		}
		if start == s.best { break }
	}
}

fn lower_targets(x i64) []i64 {
	if x <= 1 { return [i64(0)] }
	return [i64(0), x - 1]
}

fn (mut s ListReducer) open_end(xs []i64) {
	mut tape := s.g.list_nodes(xs).map(it.value)
	tape[tape.len - 1] = 1
	for _ in 0 .. 3 { s.raw(tape) }
}

fn (mut s ListReducer) coordinated() {
	n := s.best.len
	fixed := s.g.minimum == s.g.maximum
	for i in 0 .. n {
		for j in i + 1 .. math.min(n, i + 4) { s.group_search([i, j], .subtract) }
	}
	if n < s.g.maximum && s.attempt(s.best[..n - 1], .reduce) { return }
	if !fixed {
		for i in 0 .. n {
			if s.attempt(s.best[..i], .reduce) { return }
			a := s.best[i]
			for v in lower_targets(a) {
				if v >= a { continue }
				s.replace(i, v, .reduce)
				mut xs := s.best[..i + 1].clone()
				xs[i] = v
				if s.attempt(xs, .reduce) && s.best.len < n { return }
				if i == n - 1 && n < s.g.maximum { s.open_end(xs) }
			}
		}
	}
	for i in 0 .. n - 1 {
		a, b := s.best[i], s.best[i + 1]
		for v in lower_targets(a) {
			if v >= a { continue }
			if fixed { s.replace(i, v, .reduce) }
			mut moved := false
			for bump in [1, 2, 4] {
				if b + bump <= s.g.high && s.two(i, v, i + 1, b + bump) {
					moved = true
					break
				}
			}
			if moved { continue }
			for power := i64(1); power <= math.min(i64(128), s.g.high); power *= 2 {
				s.two(i, v, i + 1, power - 1)
				s.two(i, v, i + 1, power)
			}
			s.two(i, v, i + 1, s.g.high)
		}
	}
	for i in 0 .. n - 2 {
		for v in lower_targets(s.best[i]) {
			if v >= s.best[i] { continue }
			mut xs := s.best[..i + 2].clone()
			xs[i] = v
			if s.attempt(xs, .reduce) { return }
		}
	}
	if n < s.g.maximum {
		for v in lower_targets(s.best[n - 2]) {
			mut xs := s.best.clone()
			xs[n - 2] = v
			s.open_end(xs)
		}
	}
}

fn (mut s ListReducer) lower_together() {
	if s.best.len == 0 { return }
	if s.best.len >= 2 {
		mut room := s.g.high
		for x in s.best {
			if x > room {
				s.coordinated()
				return
			}
			room -= x
		}
		if s.g.minimum == s.g.maximum { return }
		if s.best.len < s.g.maximum { s.attempt(s.best[..s.best.len - 1], .reduce) }
	}
	for k := 1; k < s.best.len; k++ { s.attempt(s.best[..k], .reduce) }
	for target in lower_targets(s.best.last()) {
		mut xs := s.best.clone()
		xs[xs.len - 1] = target
		s.attempt(xs, .reduce)
		if s.best.len < s.g.maximum { s.open_end(xs) }
	}
}

fn (mut s ListReducer) neighbors() {
	for i in 0 .. s.best.len {
		s.replace(i, s.best[i] + 1, .probe)
		s.replace(i, s.g.high, .probe)
	}
	if s.best.len > 0 && s.best.len < s.g.maximum {
		mut child := s.rng.spawn_case()
		mut extended := s.best.clone()
		p := s.g.continuation_probability()
		for {
			extended << child.integer(s.g.low, s.g.high)
			if extended.len == s.g.maximum || (child.word() & 255) < u64(math.clamp(256 * (1 - p), 1, 255)) {
				s.attempt(extended, .continuation)
				break
			}
			if extended.len == s.best.len + 8 {
				mut partial := s.g.list_nodes(extended)
				partial[partial.len - 1] = Choice{ flag: true, p: p, value: 1 }
				s.interrupt(partial, true)
				break
			}
		}
	}
	for i in 0 .. s.best.len {
		for delta in 1 .. 6 {
			s.replace(i, s.best[i] + delta, .inspect)
			s.replace(i, s.best[i] - delta, .inspect)
		}
	}
}

enum ListPass {
	remove
	duplicates
	zero
	sort
	fixed_probes
	chunks
	binary
	bisect
	offset
	transfer
	together
	neighbors
}

fn (mut s ListReducer) run_pass(pass ListPass) {
	fixed := s.g.minimum == s.g.maximum
	match pass {
		.remove { s.delete_spans() }
		.duplicates { s.duplicates() }
		.zero {
			if s.g.minimum > 0 && !fixed { s.attempt([]i64{len: s.g.minimum}, .reduce) }
			for {
				before := s.best.clone()
				for i in 0 .. s.best.len { s.replace(i, 0, .reduce) }
				if fixed || before == s.best { break }
			}
		}
		.sort {
			if s.best.len > 1 {
				mut sorted_values := s.best.clone()
				sorted_values.sort()
				s.attempt(sorted_values, .reduce)
			}
		}
		.fixed_probes {
			// Sorting can move up in priority without bringing the following
			// zero and deletion probes along on the next sweep.
			if fixed {
				for i in 0 .. 2 { s.replace(i, 0, .reduce) }
				for _ in 0 .. 2 { s.interrupt(s.g.list_nodes(s.best[1..]), false) }
			}
		}
		.chunks {
			if !fixed && s.best.len > 1 { s.chunks() }
		}
		.binary { s.binary_pass(false) }
		.bisect { s.binary_pass(true) }
		.offset { s.lower_offset() }
		.transfer { s.transfer() }
		.together { s.lower_together() }
		.neighbors { s.neighbors() }
	}
}

fn (mut s ListReducer) shrink() !Report {
	for _ in 0 .. 5 {
		if s.property(s.best) != .fail { return error('unstable failure') }
		s.trace << Event{ phase: .unreported, verdict: .fail, draws: s.best.clone() }
	}
	s.seen[s.best.str()] = .fail
	s.remember(s.g.list_nodes(s.best))
	for i in 0 .. s.best.len {
		if s.best[i] <= 10 { s.replace(i, 0, .inspect) }
	}
	mut passes := [ListPass.duplicates, .zero, .sort, .fixed_probes, .chunks, .binary, .bisect,
		.offset, .transfer, .together, .neighbors]
	if s.g.minimum == s.g.maximum {
		s.attempt([i64(0), 0], .reduce)
	} else {
		passes.prepend(ListPass.remove)
	}
	// Stable priority on the next sweep: shorter, then improved, then idle.
	for {
		mut shorter := []ListPass{}
		mut improved := []ListPass{}
		mut idle := []ListPass{}
		for pass in passes {
			previous := s.best.clone()
			s.run_pass(pass)
			if s.best.len < previous.len {
				shorter << pass
			} else if s.best != previous {
				improved << pass
			} else {
				idle << pass
			}
		}
		if shorter.len + improved.len == 0 { break }
		passes = shorter.clone()
		passes << improved
		passes << idle
	}
	blob := encode(s.g.list_nodes(s.best))!
	s.trace << s.g.replay_list(blob, s.property)!
	return Report{ status: .fail, trace: s.trace, blob: blob }
}

pub fn (g Series) check_list(s Settings, property ListProperty) !Report {
	if g.kind != .list || g.low != 0 || g.high > max_i64 / 2 || (g.minimum == g.maximum && g.minimum != 2) {
		return error('unsupported list reduction domain')
	}
	return g.run_series(s, false, property)!
}
