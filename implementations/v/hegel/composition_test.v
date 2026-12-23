module hegel

fn test_equal_outputs_retain_distinct_choices() ! {
	x := i64(3)
	alias := Shape{
		kind:  .branch
		parts: [
			Shape{ kind: .constant, values: [Atom(x)] },
			Shape{ low: x, high: x },
			Shape{ kind: .sample, values: [Atom(x), Atom(x)] },
		]
	}
	g := Shape{ kind: .sequence, parts: [alias], minimum: 2, maximum: 2 }
	mut paths := map[i64]bool{}
	for trial in g.generate(Settings{ seed: 42, budget: 48 })!.trace {
		assert trial.draw.items.len == 2
		assert trial.draw.items.all((it.atom as i64) == x)
		paths[trial.choices[0].value] = true
	}
	assert paths.len == 3
}

fn test_unique_exact_integer_precision() ! {
	base := i64(1) << 60
	for kind in [ShapeKind.set, .unique] {
		g := Shape{ kind: kind, minimum: 3, maximum: 3, parts: [Shape{ low: base, high: base + 2 }] }
		run := g.generate(Settings{ seed: 5, budget: 32 })!
		assert run.trace[0].interrupted
		assert run.trace[0].choices.len == 5
		mut valid := 0
		for e in run.trace {
			if e.interrupted { continue }
			mut xs := e.draw.items.map(it.atom as i64)
			xs.sort()
			assert xs == [base, base + 1, base + 2]
			valid++
		}
		assert valid == 32
	}
}

fn test_record_mapping_after_copy() ! {
	g := Shape{
		kind:  .tuple
		parts: [
			Shape{ kind: .affine, low: 0, high: 100, scale: 3 },
			Shape{ kind: .affine, low: 0, high: 100, scale: -2, offset: 1 },
		]
	}
	for e in g.generate(Settings{ seed: 1, budget: 48 })!.trace {
		assert (e.draw.items[0].atom as i64) == 3 * e.choices[0].value
		assert (e.draw.items[1].atom as i64) == 1 - 2 * e.choices[1].value
	}
}

fn test_nested_weighted_boolean_choices() ! {
	g := Shape{
		kind:  .tuple
		parts: [
			Shape{ kind: .boolean, probability: 0.0 },
			Shape{
				kind:  .tuple
				parts: [Shape{ kind: .boolean, probability: 1.0 }, Shape{ kind: .boolean }]
			},
			Shape{ kind: .boolean, probability: 0.25 },
		]
	}
	run := g.generate(Settings{ seed: 42, budget: 14 })!
	assert run.trace.len == 14
	for trial in run.trace {
		assert trial.choices.map(it.p) == [0.0, 1.0, 0.5, 0.25]
		assert trial.choices.map(it.forced) == [true, true, false, false]
		assert !(trial.draw.items[0].atom as bool)
		assert trial.draw.items[1].items[0].atom as bool
		assert (trial.draw.items[1].items[1].atom as bool) == (trial.choices[2].value == 1)
		assert (trial.draw.items[2].atom as bool) == (trial.choices[3].value == 1)
	}
	assert run.trace[1].choices.map(it.value) == [i64(0), 1, 0, 1]
	assert run.trace[12].choices.map(it.value) == [i64(0), 1, 1, 0]
}

fn test_nested_probability_validation() {
	g := Shape{ kind: .tuple, parts: [Shape{ kind: .boolean, probability: 1.01 }] }
	if _ := g.generate(Settings{ seed: 42, budget: 1 }) {
		assert false
	}
}
