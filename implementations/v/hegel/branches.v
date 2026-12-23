module hegel

import math.big
import encoding.binary

pub enum BranchOp {
	branch
	integer
	boolean
}

pub struct BranchStep {
pub:
	op     BranchOp
	source int
	bounds WideIntegers
}

// The root has index zero. Branches are numbered by creation order.
// Callbacks receive values in execution order, including revisited children.
pub struct BranchPlan {
pub:
	steps  []BranchStep
	shrink bool
}

pub type BranchValue = big.Integer | bool
pub type BranchProperty = fn ([]BranchValue) Verdict

pub struct BranchTrial {
pub:
	draws    []BranchValue
	phase    Phase
	verdict  Verdict
	accepted bool
	// Number of child records retained by an interrupted deletion.
	depth int
}

pub struct BranchReport {
pub:
	status Status
	trace  []BranchTrial
	blob   string
}

struct BranchSlot {
	step  BranchStep
	index int
}

struct Layout {
mut:
	streams [][]BranchSlot = [[]BranchSlot{}]
	groups  [][]int
	draws   []BranchStep
}

fn (p BranchPlan) layout() !Layout {
	mut layout := Layout{}
	mut depths := [0]
	mut groups := map[string][]int{}
	mut order := []string{}
	for step in p.steps {
		i := step.source
		if i < 0 || i >= depths.len { return error('unknown stream') }
		if step.op == .branch {
			if depths[i] >= 100 { return error('branch nesting limit') }
			layout.streams[i] << BranchSlot{step, depths.len}
			depths << depths[i] + 1
			layout.streams << []BranchSlot{}
			continue
		}
		if step.op == .integer { step.bounds.validate_settings(Settings{})! }
		if i == 0 {
			key := step.op.str()
			if key !in groups { order << key }
			groups[key] << layout.draws.len
		}
		layout.streams[i] << BranchSlot{step, layout.draws.len}
		layout.draws << step
	}
	// Each direct draw has a public generator span and a primitive span.
	for key in order {
		group := groups[key]
		if group.len > 1 {
			layout.groups << group
			layout.groups << group
		}
	}
	return layout
}

fn (p BranchPlan) sample(mut rng Stream, minimal bool) []BranchValue {
	mut streams := [rng]
	mut draws := []BranchValue{}
	for step in p.steps {
		i := step.source
		match step.op {
			.branch {
				mut child := Stream{ weights: streams[i].weights }
				for k in 0 .. 4 { child.state[k] = streams[i].word() }
				streams << child
			}
			.boolean { draws << (!minimal && streams[i].coin(0.5)) }
			.integer {
				g := step.bounds
				draws << if minimal {
					clipped(big.zero_int, g.low, g.high)
				} else {
					g.draw(mut streams[i])
				}
			}
		}
	}
	return draws
}

fn branch_key(draws []BranchValue) string {
	mut parts := []string{}
	for value in draws {
		match value {
			bool { parts << value.str() }
			big.Integer { parts << value.str() }
		}
	}
	return parts.join(',')
}

fn (l Layout) copy_draw(mut rng Stream, source []BranchValue) []BranchValue {
	group := l.groups[rng.index(l.groups.len)]
	i := rng.index(group.len)
	j := rng.index(group.len - 1)
	a, b := group[i], group[if j >= i { j + 1 } else { j }]
	x, y := l.draws[a].bounds, l.draws[b].bounds
	if x.low != y.low || x.high != y.high { return []BranchValue{} }
	mut draws := source.clone()
	if (rng.word() >> 63 == 1) == (a < b) { draws[b] = source[a] } else { draws[a] = source[b] }
	return draws
}

fn (l Layout) write_stream(mut raw []u8, i int, draws []BranchValue) ! {
	offset := raw.len
	raw << [u8(0), 0, 0, 0]
	binary.little_endian_put_u32_at(mut raw, u32(l.streams[i].len), offset)
	for slot in l.streams[i] {
		if slot.step.op == .branch {
			raw << u8(5)
			l.write_stream(mut raw, slot.index, draws)!
		} else {
			x := draws[slot.index]
			match x {
				bool { raw << [u8(1), u8(x)] }
				big.Integer { slot.step.bounds.write_integer(mut raw, x)! }
			}
		}
	}
}

fn (l Layout) blob(draws []BranchValue) !string {
	mut raw := []u8{}
	l.write_stream(mut raw, 0, draws)!
	return encode_envelope(raw)
}

// Validate the entire tape first, then traverse only the consumed prefix
// of each child. Store by draw index to restore callback order.
fn (l Layout) consume(data []u8, i int, mut draws []BranchValue) ! {
	if data.len < 4 || binary.little_endian_u32(data) < u32(l.streams[i].len) {
		return error('exhausted stream')
	}
	mut pos := 4
	for slot in l.streams[i] {
		end := record_end(data, pos, 0)!
		match slot.step.op {
			.branch {
				if data[pos] != 5 { return error('expected child') }
				l.consume(data[pos + 1..end], slot.index, mut draws)!
			}
			.boolean {
				if data[pos] != 1 { return error('expected boolean') }
				draws[slot.index] = data[pos + 1] != 0
			}
			.integer { draws[slot.index] = slot.step.bounds.read_integer(data[pos..end])! }
		}
		pos = end
	}
}

pub fn (p BranchPlan) replay(blob string, property BranchProperty) !BranchReport {
	l := p.layout()!
	data := payload(blob)!
	r := reader(data)!
	r.finish()!
	mut draws := []BranchValue{len: l.draws.len, init: BranchValue(false)}
	l.consume(data, 0, mut draws)!
	verdict := property(draws)
	if verdict !in [.pass, .fail] { return error('rejected replay') }
	return BranchReport{ status: if verdict == .fail { Status.fail } else { Status.pass }, trace: [BranchTrial{ phase: .final, draws: draws, verdict: verdict }], blob: l.blob(draws)! }
}

pub fn (p BranchPlan) check(s Settings, property BranchProperty) !BranchReport {
	if s.budget < 1 { return error('invalid budget') }
	l := p.layout()!
	mut parent := root(s.seed)
	mut trace := []BranchTrial{}
	mut source := []BranchValue{}
	mut seen := map[string]bool{}
	mut left, mut valid, mut rejected := 0, 0, 0
	for valid < s.budget {
		mut draws := []BranchValue{}
		for left > 0 {
			left--
			candidate := l.copy_draw(mut parent, source)
			if candidate.len > 0 && branch_key(candidate) !in seen {
				draws = candidate.clone()
				break
			}
		}
		minimal := trace.len == 0 && s.budget > 1
		mut rng := if minimal { Stream{} } else { parent.spawn_case() }
		fresh := draws.len == 0
		if fresh { draws = p.sample(mut rng, minimal) }
		verdict := property(draws)
		trace << BranchTrial{ draws: draws, phase: .generate, verdict: verdict }
		if verdict == .fail {
			for _ in 0 .. (if p.shrink { 5 } else { 4 }) {
				if property(draws) != .fail { return error('unstable failure') }
				trace << BranchTrial{ draws: draws, phase: .unreported, verdict: .fail }
			}
			if p.shrink {
				draws = if draws.len == 2 {
					p.reduce_two(draws, property, mut trace)!
				} else {
					p.reduce_leaf(draws, property, mut trace)!
				}
			}
			final := p.replay(l.blob(draws)!, property)!
			if final.status != .fail { return error('unstable final failure') }
			trace << final.trace
			return BranchReport{ status: .fail, trace: trace, blob: final.blob }
		}
		seen[branch_key(draws)] = true
		if verdict == .pass {
			valid++
			if valid >= 10 && fresh && l.groups.len > 0 {
				source = draws.clone()
				left = 5
			}
		} else {
			rejected++
			if valid < 10 && rejected >= 50 && !s.suppress_filter {
				return BranchReport{ status: .health_check, trace: trace }
			}
			if rejected > 458 + 100 * valid { break }
		}
		if p.steps.len == 0 { break }
	}
	return BranchReport{ status: if valid == 0 { Status.unsatisfiable } else { Status.pass }, trace: trace }
}

fn (mut s Reducer) interrupt(depth int, count int) {
	for _ in 0 .. count {
		s.runner.trace << Event{ phase: .shrink, verdict: .interrupted, interrupted_depth: depth }
	}
}

fn (p BranchPlan) reduce_leaf(draws []BranchValue, property BranchProperty, mut trace []BranchTrial) ![]BranchValue {
	depth := p.steps.len - 1
	if depth < 1 || draws.len != 1 || p.steps.last().op != .integer {
		return error('expected one nested integer')
	}
	for i, step in p.steps {
		if step.source != i { return error('expected a chain') }
	}
	g := p.steps.last().bounds
	base := if g.low > big.zero_int {
		g.low - big.one_int
	} else if g.high < big.zero_int {
		g.high + big.one_int
	} else {
		big.zero_int
	}
	if g.high - g.low > big.integer_from_i64(max_i64 - 5) {
		return error('shrink distance too large')
	}
	mut runner := Runner{
		gen:      Integers{ low: (g.low - base).str().i64(), high: (g.high - base).str().i64() }
		property: fn [base, property] (offset i64) Verdict {
			return property([BranchValue(base + big.integer_from_i64(offset))])
		}
	}
	x := draws[0] as big.Integer
	best := runner.shrink_at((x - base).str().i64(), depth)!
	for e in runner.trace {
		if e.interrupted_depth > 0 {
			trace << BranchTrial{ phase: .shrink, verdict: .interrupted, depth: e.interrupted_depth }
		} else {
			trace << BranchTrial{ phase: .shrink, verdict: e.verdict, accepted: e.accepted, draws: [BranchValue(base + big.integer_from_i64(e.draws[0]))] }
		}
	}
	return [BranchValue(base + big.integer_from_i64(best))]
}
