module hegel

fn sum9(xs []i64) Verdict {
	mut sum := i64(0)
	for x in xs { sum += x }
	return if sum >= 9 { Verdict.fail } else { Verdict.pass }
}

fn test_generated_list_tapes_replay() ! {
	for bounds in [[0, 0], [2, 2], [0, 6], [3, 5], [5, 10]] {
		g := Series{ kind: .list, minimum: bounds[0], maximum: bounds[1], low: -10, high: 10 }
		for source in g.generate(Settings{ seed: 291, budget: 48 })!.trace {
			e := g.inspect_list(encode(source.nodes)!, sum9)!
			assert e.phase == .final
			assert e.verdict == sum9(source.draws)
			assert e.draws == source.draws
			assert e.nodes.len == source.nodes.len
			for i, n in e.nodes {
				assert n.value == source.nodes[i].value
				assert n.flag == source.nodes[i].flag
				assert n.forced == source.nodes[i].forced
				if n.flag {
					assert n.p == source.nodes[i].p
				}
			}
		}
	}
}

fn test_list_prefix_and_raised_threshold() ! {
	g := Series{ kind: .list, minimum: 3, maximum: 5, low: 0, high: 3 }
	blob := 'AAgAAAABAQAKAQAAAAMBAQAKAQAAAAMBAQAKAQAAAAMBAAEB'
	e := g.replay_list(blob, sum9)!
	assert e.draws == [i64(3), 3, 3]
	assert e.nodes.len == 7
	assert e.nodes[4].forced && !e.nodes[6].forced
	raised := fn (_ []i64) Verdict { return .pass }
	fixed := g.inspect_list(blob, raised)!
	assert fixed.nodes == e.nodes
	assert fixed.verdict == .pass
	if _ := g.replay_list(blob, raised) {
		assert false
	}
	for bad in ['AAYAAAABAQAKAQAAAAMBAQAKAQAAAAMBAQAKAQAAAAM=', encode([Choice{ flag: true }])!,
		encode([Choice{ value: 1 }])!] {
		if _ := g.inspect_list(bad, sum9) {
			assert false
		}
	}
}

fn test_list_stop_at_maximum_and_fixed_prefix() ! {
	g := Series{ kind: .list, maximum: 1, low: 0, high: 9 }
	more := Choice{ flag: true, value: 1 }
	stop := Choice{ flag: true }
	n := Choice{ value: 9 }
	e := g.replay_list(encode([more, n, stop])!, sum9)!
	assert e.nodes[2].forced
	for tape in [[more, n, more], [more, n], [more, n, n]] {
		assert g.replay_list(encode(tape)!, sum9)!.nodes == e.nodes
	}
	for bad in [[more, more, stop], [n, n, stop], [more]] {
		if _ := g.inspect_list(encode(bad)!, sum9) {
			assert false
		}
	}
	fixed := Series{ kind: .list, minimum: 1, maximum: 1, low: 0, high: 9 }
	assert fixed.replay_list(encode([n, n])!, sum9)!.draws == [i64(9)]
}

fn test_forced_list_start_and_nested_records() ! {
	g := Series{ kind: .list, minimum: 1, maximum: 2, low: 0, high: 9 }
	more := Choice{ flag: true, value: 1 }
	stop := Choice{ flag: true }
	n := Choice{ value: 9 }
	expected := g.replay_list(encode([more, n, more, n, stop])!, sum9)!
	for start in [stop, n, more] {
		assert g.replay_list(encode([start, n, more, n])!, sum9)!.nodes == expected.nodes
	}
	// Clone with one Boolean, integer, ordinary continuation, integer, bytes.
	raw := [u8(5), 0, 0, 0, 5, 1, 0, 0, 0, 1, 0, 0, 0, 9, 1, 1, 0, 0, 9, 3, 1, 0, 0, 0, 65]
	assert g.replay_list(encode_envelope(raw)!, sum9)!.nodes == expected.nodes
	if _ := g.inspect_list(encode_envelope(raw[..raw.len - 1])!, sum9) {
		assert false
	}
	for bad in [[stop, n], [stop, n, n], [n, more, stop], [n, Choice{ value: 10 }, stop]] {
		if _ := g.inspect_list(encode(bad)!, sum9) {
			assert false
		}
	}
}

fn test_counted_recomputes_suffix_bounds() ! {
	g := Counted{ high: 8, sized: true }
	two := Choice{ value: 2 }
	four := Choice{ value: 4 }
	e := g.replay(encode([two, four, four])!, sum9)!
	assert e.nodes[0].high == 8
	assert e.nodes[1].high == 4
	assert e.draws == [i64(2), 4, 4]
	smaller := g.inspect(encode([Choice{ value: 1 }, four, four])!, sum9)!
	assert smaller.nodes.len == 2
	assert smaller.nodes[1].high == 8
	assert smaller.verdict == .pass
	for bad in [[two, four], [two, four, Choice{ flag: true }], [two, four, Choice{ value: 5 }]] {
		if _ := g.inspect(encode(bad)!, sum9) {
			assert false
		}
	}
}

fn test_list_minimal_failure_and_changed_property() ! {
	g := Series{ kind: .list, high: 3, maximum: 4 }
	r := g.check_list(Settings{ seed: 42, budget: 128 }, sum9)!
	e := g.replay_list(r.blob, sum9)!
	assert e.draws == [i64(3), 3, 3]
	assert e.nodes.len == 7
	changed := fn (xs []i64) Verdict {
		return if xs.len > 3 && sum9(xs) == .fail { Verdict.fail } else { Verdict.pass }
	}
	assert g.inspect_list(r.blob, changed)!.verdict == .pass
	if _ := g.replay_list(r.blob, changed) {
		assert false
	}
}

fn test_fixed_pair_reordering_does_not_promote_deletion() ! {
	g := Series{ kind: .list, high: 9, minimum: 2, maximum: 2 }
	r := g.check_list(Settings{ seed: 8802065995614469676, budget: 3 }, fn (xs []i64) Verdict {
		return if xs[0] + xs[1] >= 7 { Verdict.fail } else { Verdict.pass }
	})!
	assert r.trace.len == 37
	assert r.trace[33].draws == [i64(0), 1]
	for e in r.trace[34..36] {
		assert e.verdict == .interrupted
		assert e.nodes.len == 1 && e.nodes[0].value == 7
	}
	assert r.trace.last().draws == [i64(0), 7]
}
