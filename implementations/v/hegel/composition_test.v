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
