module hegel

fn test_mutated_count_repairs_generation_only() ! {
	g := Counted{ high: 2, sized: true }
	r := g.check(Settings{ seed: 4, budget: 11 }, fn (_ i64) Verdict { return .pass })!
	assert r.trace[9].draws == [i64(1), 2]
	assert r.trace[10].draws == [i64(2), 1, 0]
	// The same out-of-range element must be rejected in an explicit tape.
	bad := encode([Choice{ value: 2 }, Choice{ value: 2 }, Choice{ value: 0 }])!
	if _ := g.inspect(bad, fn (_ []i64) Verdict { return .fail }) {
		assert false
	}
}

fn test_counted_minima_and_bounds() ! {
	for sized in [false, true] {
		g := Counted{ high: 10, sized: sized }
		for k in 0 .. 11 {
			r := g.check(Settings{ seed: 42, budget: 80 }, fn [k] (n i64) Verdict {
				if n >= k { return .fail }
				return .pass
			})!
			assert r.status == .fail
			assert r.trace.last().draws == count_zeros(k)
			for e in r.trace {
				n := e.draws[0]
				assert (e.verdict == .interrupted) == (e.draws.len != n + 1)
				for node in e.nodes[1..] {
					assert node.high == if sized { 10 / n } else { 10 }
					assert node.value >= 0 && node.value <= node.high
				}
			}
			replay := g.replay(r.blob, fn [k] (xs []i64) Verdict {
				if xs[0] >= k { return .fail }
				return .pass
			})!
			assert replay.draws == r.trace.last().draws
			fixed := g.inspect(r.blob, fn [k] (xs []i64) Verdict {
				if xs[0] > k { return .fail }
				return .pass
			})!
			assert fixed.verdict == .pass
			if sized && k == 3 {
				assert r.trace.len == 204
				assert r.trace.filter(it.verdict == .interrupted).len == 168
			}
		}
	}
}

fn test_counted_overrun_and_filter() ! {
	g := Counted{ high: 32, sized: true }
	r := g.check(Settings{ seed: 0, budget: 32 }, fn (_ i64) Verdict { return .fail })!
	assert r.trace.any(it.verdict == .interrupted && it.draws.len == 17)
	bad := g.check(Settings{ seed: 0, budget: 32 }, fn (_ i64) Verdict { return .reject })!
	assert bad.status == .health_check
	assert bad.trace.len == 50
}

fn test_total_retains_original_readings() ! {
	s := Settings{ seed: 275, budget: 1 }
	for shared in [false, true] {
		g := Counted{ low: 0, high: 10, sized: shared }
		r := g.check_total(s, fn (total i64) Verdict {
			return if total >= 13 { Verdict.fail } else { Verdict.pass }
		})!
		if shared {
			assert r.status == .pass
		} else {
			assert r.trace.len == 6
			assert r.trace.last().draws == [i64(3), 7, 3, 3]
			for e in r.trace[1..5] { assert e.phase == .unreported }
		}
	}
}

fn test_counted_sum_to_empty() ! {
	g := Counted{ high: 10 }
	r := g.check_empty_total(Settings{ seed: 275, budget: 1 }, fn (_ i64) Verdict {
		return .fail
	})!
	assert r.trace[6].draws == [i64(0)]
	assert !r.trace[6].accepted
	assert r.blob == 'AAEAAAAACgEAAAAA'
}

fn test_counted_sum_unit() ! {
	g := Counted{ high: 10 }
	r := g.check_unit_total(Settings{ seed: 38, budget: 1 }, fn (total i64) Verdict {
		return if total > 0 { Verdict.fail } else { Verdict.pass }
	})!
	assert r.trace[7].accepted
	assert r.trace[8].verdict == .pass
	assert r.trace.last().draws == [i64(1), 1]
}

fn test_lower_counted_sum_unit() ! {
	g := Counted{ high: 10 }
	r := g.check_unit_total(Settings{ seed: 275, budget: 1 }, fn (total i64) Verdict {
		return if total > 0 { Verdict.fail } else { Verdict.pass }
	})!
	assert r.trace[11].accepted
	assert r.trace[9].verdict == .interrupted
	assert r.trace.last().draws == [i64(1), 1]
}
