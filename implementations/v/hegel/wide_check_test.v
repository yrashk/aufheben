module hegel

import math.big

fn test_wide_translation() ! {
	for width in [63, 64, 127, 128, 256, 512, 1024] {
		pivot := big.one_int.left_shift(u32(width))
		end := pivot + big.integer_from_int(256)
		for negative in [false, true] {
			g := if negative {
				WideIntegers{ low: end.neg(), high: pivot.neg() }
			} else {
				WideIntegers{ low: pivot, high: end }
			}
			predicate := fn [pivot] (x big.Integer) Verdict {
				d := x.abs() - pivot
				if d % big.integer_from_int(3) != big.zero_int { return .reject }
				if d >= big.integer_from_int(17) { return .fail }
				return .pass
			}
			for seed in 0 .. 8 {
				r := g.check(Settings{ seed: u64(seed), budget: 64 }, predicate)!
				assert r.status == .fail
				last := r.trace.last()
				assert last.phase == .final
				assert last.value.abs() == pivot + big.integer_from_int(18)
				assert g.inspect(r.blob)! == last.value
				mut confirmations := 0
				for trial in r.trace {
					assert trial.value >= g.low && trial.value <= g.high
					assert trial.verdict == predicate(trial.value)
					if trial.accepted {
						assert trial.phase == .shrink && trial.verdict == .fail
					}
					if trial.phase == .unreported { confirmations++ }
				}
				assert confirmations == 5
			}
		}
	}
}

fn test_wide_rejection_exhaustion() ! {
	base := big.one_int.left_shift(128)
	g := WideIntegers{ low: base, high: base + big.one_int }
	reject := fn (_ big.Integer) Verdict { return .reject }
	early := g.check(Settings{ seed: 42, budget: 1 }, reject)!
	assert early.status == .health_check
	assert early.trace.len == 50
	late := g.check(Settings{ seed: 42, budget: 1, suppress_filter: true }, reject)!
	assert late.status == .unsatisfiable
	assert late.trace.len == 459
}
