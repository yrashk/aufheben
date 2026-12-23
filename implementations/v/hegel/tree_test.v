module hegel

fn check_tree_value(x Value, depth int, lo i64, hi i64) int {
	if x.kind == .integer {
		n := x.atom as i64
		assert n >= lo && n <= hi
		return 1
	}
	assert depth > 0 && x.kind == .tuple && x.items.len == 2
	return check_tree_value(x.items[0], depth - 1, lo, hi) + check_tree_value(x.items[1], depth - 1, lo, hi)
}

fn test_recursive_generation_and_replay() ! {
	for depth in [0, 1, 3, 8, 16] {
		for leaves in [1, 2, 7, 31] {
			g := Shape{ kind: .tree, depth: depth, leaves: leaves, low: min_i64, high: min_i64 + 255 }
			for t in g.generate(Settings{ seed: 42, budget: 32 })!.trace {
				if t.interrupted { continue }
				assert check_tree_value(t.draw, depth, g.low, g.high) <= leaves
				replayed := g.replay_tree(encode(t.choices)!)!
				assert replayed.draw == t.draw
				assert replayed.choices == t.choices
			}
		}
	}
}

fn test_tree_abandoned_leaf_still_consumes_decision() ! {
	g := Shape{ kind: .tree, depth: 1, leaves: 1, low: 1, high: 3 }
	t := g.generate(Settings{ seed: 4, budget: 1 })!.trace[0]
	assert t.choices.map(it.value) == [i64(1), 0, 2, 0, 0, 3, 0]
	assert t.choices[4].p == 1.0 / 5
	assert t.draw.atom as i64 == 3
	mut changed := t.choices.clone()
	changed[3] = Choice{ value: 2 }
	assert g.replay_tree(encode(changed)!)!.choices == t.choices
	changed[4] = Choice{ value: 2 }
	if _ := g.replay_tree(encode(changed)!) {
		assert false
	}
}

fn test_only_final_forced_marker_may_be_omitted() ! {
	g := Shape{ kind: .tree, depth: 0, leaves: 1, low: 1, high: 3 }
	mut nodes := []Choice{}
	for i in 1 .. 4 {
		nodes << Choice{ flag: true }
		nodes << Choice{ value: i }
		if i < 3 {
			if _ := g.replay_tree(encode(nodes)!) {
				assert false
			}
			nodes << Choice{ flag: true, value: 1 }
		}
	}
	t := g.replay_tree(encode(nodes)!)!
	assert t.choices.last().forced && t.choices.last().value == 0
	assert t.draw.atom as i64 == 3
}
