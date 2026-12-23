module hegel

import math

pub enum Verdict {
	pass
	reject
	fail
	interrupted
}

pub enum Phase {
	generate
	unreported
	shrink
	final
}

pub enum Status {
	pass
	fail
	health_check
	unsatisfiable
}

pub struct Settings {
pub:
	seed            u64
	budget          int = 100
	suppress_filter bool
}

pub struct Integers {
pub:
	low    i64
	high   i64
	scale  i64 = 1
	offset i64
}

pub struct Choice {
pub:
	unsigned ?UnsignedChoice
	value  i64
	low    i64
	high   i64
	flag   bool
	p      f64
	forced bool
}

pub struct Event {
	interrupted_depth int
pub:
	phase    Phase
	verdict  Verdict
	accepted bool
	draws    []i64
	nodes    []Choice
}

pub struct Report {
pub:
	status Status
	trace  []Event
	blob   string
}

pub type Property = fn (i64) Verdict

struct Runner {
	gen      Integers
	property Property @[required]
mut:
	trace []Event
}

fn (mut r Runner) invoke(x i64, phase Phase, eligible bool) bool {
	y := r.gen.scale * x + r.gen.offset
	result := r.property(y)
	r.trace << Event{
		phase:    phase
		verdict:  result
		accepted: eligible && result == .fail
		draws:    [y]
		nodes:    [Choice{ value: x, low: r.gen.low, high: r.gen.high }]
	}
	return result == .fail
}

fn (g Integers) validate() ! {
	if g.low > g.high { return error('invalid bounds') }
	if g.scale != 1 || g.offset != 0 {
		for x in [g.low, g.high] {
			v := f64(x) * f64(g.scale) + f64(g.offset)
			if math.abs(v) >= 9223372036854775808.0 { return error('affine overflow') }
		}
	}
}

pub fn (g Integers) check(s Settings, property Property) !Report {
	g.validate()!
	if s.budget < 1 { return error('empty budget') }
	mut engine := Runner{ gen: g, property: property }
	mut stream := root(s.seed)
	mut valid := 0
	mut rejected := 0
	for valid < s.budget {
		mut x := math.max(g.low, math.min(g.high, i64(0)))
		if s.budget == 1 || valid + rejected > 0 {
			mut rng := stream.spawn_case()
			x = rng.integer(g.low, g.high)
		}
		if engine.invoke(x, .generate, false) {
			for _ in 0 .. 5 {
				if !engine.invoke(x, .unreported, false) { return error('unstable failure') }
			}
			best := engine.shrink(x)!
			if !engine.invoke(best, .final, false) { return error('stale failure') }
			return Report{ status: .fail, trace: engine.trace, blob: encode(engine.trace.last().nodes)! }
		}
		if engine.trace.last().verdict == .pass {
			valid++
		} else {
			rejected++
			if valid < 10 && rejected >= 50 && !s.suppress_filter {
				return Report{ status: .health_check, trace: engine.trace }
			}
			if rejected > 458 + 100 * valid {
				return Report{ status: if valid == 0 { Status.unsatisfiable } else { Status.pass }, trace: engine.trace }
			}
		}
	}
	return Report{ trace: engine.trace }
}

pub fn (g Integers) inspect(blob string, property Property) !Event {
	g.validate()!
	tape := decode_choices(single_payload(blob)!)!
	if tape.len == 0 || tape[0].flag || tape[0].value < g.low || tape[0].value > g.high {
		return error('incompatible integer')
	}
	mut r := Runner{ gen: g, property: property }
	r.invoke(tape[0].value, .final, false)
	return r.trace[0]
}

pub fn booleans(s Settings, p f64) !Report {
	if p < 0 || p > 1 || s.budget < 1 { return error('invalid probability or budget') }
	mut stream := root(s.seed)
	mut trace := []Event{}
	for i in 0 .. s.budget {
		mut b := p == 1
		if s.budget == 1 || i > 0 {
			mut rng := stream.spawn_case()
			b = rng.coin(p)
		}
		x := i64(b)
		trace << Event{ draws: [x], nodes: [Choice{ value: x, flag: true, p: p, forced: p == 0 || p == 1 }] }
	}
	return Report{ trace: trace }
}

// replay rejects stale failures. inspect exposes the observed verdict for
// differential tests that intentionally change the predicate.
pub fn (g Integers) replay(blob string, property Property) !Event {
	e := g.inspect(blob, property)!
	if e.verdict != .fail { return error('did not reproduce') }
	return e
}
