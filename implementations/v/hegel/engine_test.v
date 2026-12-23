module hegel

fn even_threshold(x i64) Verdict {
	if x % 2 != 0 { return .reject }
	if x >= 17 { return .fail }
	return .pass
}

fn test_minimum_and_stale_replay() ! {
	g := Integers{ low: 0, high: 255 }
	for seed in 0 .. 16 {
		report := g.check(Settings{ seed: u64(seed), budget: 128 }, even_threshold)!
		assert report.status == .fail
		assert report.trace.last().draws == [i64(18)]
		assert g.replay(report.blob, even_threshold)! == report.trace.last()
		assert g.inspect(report.blob, fn (_ i64) Verdict { return .pass })!.verdict == .pass
		if _ := g.replay(report.blob, fn (_ i64) Verdict { return .pass }) {
			assert false
		}
	}
}

fn test_full_width_and_tagged_tapes() ! {
	g := Integers{ low: min_i64, high: max_i64 }
	r := g.check(Settings{ seed: 2, budget: 32 }, fn (_ i64) Verdict { return .pass })!
	assert r.trace[7].draws == [i64(4194303)]
	for e in r.trace {
		blob := encode(e.nodes)!
		assert decode(blob)![0].value == e.draws[0]
	}
	assert decode('AXicY2QAAi4OBjhoAAABhgCU')![0].value == min_i64
}

fn test_exponential_tail() ! {
	g := Integers{ low: -576460752303423488, high: 576460752303423487 }
	r := g.check(Settings{ seed: 4354685564938297413, budget: 31 }, fn (_ i64) Verdict {
		return .pass
	})!
	assert r.trace[20].draws == [i64(16799532604653694)]
}

fn test_child_interval() ! {
	g := Series{ kind: .dependent, low: -100, high: 100 }
	for e in g.generate(Settings{ seed: 1212, budget: 128 })!.trace {
		x := e.draws
		assert (x[0] <= x[2] && x[2] <= x[1]) || (x[1] <= x[2] && x[2] <= x[0])
	}
}

fn test_budget_and_forcing() ! {
	for p in [0.0, 0.5, 1.0] {
		r := booleans(Settings{ seed: 36, budget: 13 }, p)!
		assert r.trace.len == 13
		for e in r.trace {
			assert e.nodes[0].forced == (p != 0.5)
		}
	}
}

fn test_sign_extension_and_unused_records() ! {
	assert decode('AAEAAAAABAAAAAAAAACA//////////8=')![0].value == min_i64
	assert decode('AAEAAAAABP////////9/AAAAAAAAAAA=')![0].value == max_i64
	for blob in ['AAEAAAAABAAAAAAAAACAAAAAAAAAAAA=', 'AAEAAAAABP////////9///////////8='] {
		if _ := decode(blob) { assert false }
	}
	g := Integers{ low: 0, high: 0 }
	for blob in ['AAIAAAAACgEAAAAABQAAAAA=', 'AAIAAAAACgEAAAAABAEAAAAA2AAA'] {
		e := g.inspect(blob, fn (_ i64) Verdict { return .fail })!
		assert e.draws == [i64(0)]
		assert encode(e.nodes)! == 'AAEAAAAACgEAAAAA'
	}
	if _ := g.inspect('AAIAAAAACgEAAAAABQEAAAA=', fn (_ i64) Verdict { return .fail }) {
		assert false
	}
}

fn test_overlapping_integer_landmarks_count_once() ! {
	positive := Integers{ low: 2147483562, high: 2147483689 }
	p := positive.check(Settings{ seed: 2391376802753293397, budget: 32 }, fn (_ i64) Verdict { return .pass })!
	assert p.trace[15].draws == [i64(2147483648)]
	negative := Integers{ low: -2147483680, high: -2147483552 }
	n := negative.check(Settings{ seed: 5082720492202755357, budget: 10 }, fn (_ i64) Verdict { return .pass })!
	assert n.trace[1].draws == [i64(-2147483552)]
}
