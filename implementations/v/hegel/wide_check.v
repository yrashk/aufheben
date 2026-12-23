module hegel

import math.big

pub type WideProperty = fn (big.Integer) Verdict

pub struct WideTrial {
pub:
	value    big.Integer
	phase    Phase
	verdict  Verdict
	accepted bool
}

pub struct WideReport {
pub:
	status Status
	trace  []WideTrial
	blob   string
}

// Preserve the direction toward zero while moving a narrow interval into
// the signed reducer. Keep nonzero domains away from its zero shortcut.
fn (g WideIntegers) reduce(x big.Integer, property WideProperty, mut trace []WideTrial) !big.Integer {
	span := g.high - g.low
	if span > big.integer_from_i64(max_i64 - 5) { return error('shrink distance too large') }
	base := if g.low > big.zero_int {
		g.low - big.one_int
	} else if g.high < big.zero_int {
		g.high + big.one_int
	} else {
		big.zero_int
	}
	gen := Integers{ low: (g.low - base).str().i64(), high: (g.high - base).str().i64() }
	mut runner := Runner{
		gen:      gen
		property: fn [base, property] (offset i64) Verdict {
			return property(base + big.integer_from_i64(offset))
		}
	}
	best := runner.shrink((x - base).str().i64())!
	for e in runner.trace {
		trace << WideTrial{ value: base + big.integer_from_i64(e.draws[0]), phase: e.phase, verdict: e.verdict, accepted: e.accepted }
	}
	return base + big.integer_from_i64(best)
}

pub fn (g WideIntegers) check(s Settings, property WideProperty) !WideReport {
	g.validate_settings(s)!
	mut parent := root(s.seed)
	mut trace := []WideTrial{}
	mut valid, mut bad := 0, 0
	for valid < s.budget {
		mut x := clipped(big.zero_int, g.low, g.high)
		if s.budget == 1 || trace.len > 0 {
			mut child := parent.spawn_case()
			x = g.draw(mut child)
		}
		verdict := property(x)
		trace << WideTrial{ value: x, phase: .generate, verdict: verdict }
		if verdict == .fail {
			for _ in 0 .. 5 {
				if property(x) != .fail { return error('unstable failure') }
				trace << WideTrial{ value: x, phase: .unreported, verdict: .fail }
			}
			best := g.reduce(x, property, mut trace)!
			if property(best) != .fail { return error('stale failure') }
			trace << WideTrial{ value: best, phase: .final, verdict: .fail }
			return WideReport{ status: .fail, trace: trace, blob: g.blob(best)! }
		}
		if verdict == .pass {
			valid++
		} else {
			bad++
			if valid < 10 && bad >= 50 && !s.suppress_filter {
				return WideReport{ status: .health_check, trace: trace }
			}
			if bad > 458 + 100 * valid {
				return WideReport{ status: if valid > 0 {
					Status.pass
				} else {
					Status.unsatisfiable
				}, trace: trace }
			}
		}
	}
	return WideReport{ status: .pass, trace: trace }
}
