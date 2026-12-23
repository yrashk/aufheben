module hegel

import math.big

fn branch_int(source int, lo int, hi int) BranchStep {
	return BranchStep{ op: .integer, source: source, bounds: WideIntegers{ low: big.integer_from_int(lo), high: big.integer_from_int(hi) } }
}

fn test_nested_scalar_property() ! {
	plan := BranchPlan{ shrink: true, steps: [BranchStep{ op: .branch },
		BranchStep{ op: .branch, source: 1 }, branch_int(2, 0, 100)] }
	threshold := fn (xs []BranchValue) Verdict {
		if (xs[0] as big.Integer) >= big.integer_from_int(17) { return .fail }
		return .pass
	}
	for seed in 0 .. 8 {
		run := plan.check(Settings{ seed: u64(seed), budget: 80 }, threshold)!
		assert run.status == .fail
		assert run.trace.last().phase == .final
		assert (run.trace.last().draws[0] as big.Integer) == big.integer_from_int(17)
		assert run.trace.any(it.depth == 1 && it.draws.len == 0)
		assert run.trace.any(it.depth == 2 && it.draws.len == 0)
		assert plan.replay(run.blob, threshold)!.status == .fail
		assert plan.replay(run.blob, fn (xs []BranchValue) Verdict {
			if (xs[0] as big.Integer) >= big.integer_from_int(18) { return .fail }
			return .pass
		})!.status == .pass
	}
}

fn test_independent_branch_cursors() ! {
	fork := BranchStep{ op: .branch }
	yes := fn (_ []BranchValue) Verdict { return .fail }
	flag := BranchStep{ op: .boolean, source: 1 }
	x := branch_int(2, -10, 10)
	y := branch_int(1, 1, 30)
	p := BranchPlan{ steps: [fork, fork, flag, x, y] }
	q := BranchPlan{ steps: [fork, fork, x, flag, y] }
	for seed in 0 .. 16 {
		s := Settings{ seed: u64(seed), budget: 1 }
		r := p.check(s, yes)!
		assert q.check(s, yes)!.blob == r.blob
		assert q.replay(r.blob, yes)!.blob == r.blob
		short := BranchPlan{ steps: [fork, fork, x] }
		assert short.replay(r.blob, yes)!.blob == short.check(s, yes)!.blob
		for steps in [[fork, y], [fork, flag, y, y], [fork, fork, x, x]] {
			bad := BranchPlan{ steps: steps }
			if _ := bad.replay(r.blob, yes) {
				assert false
			}
		}
	}
}

fn test_mixed_parent_copy_spans() ! {
	b := BranchStep{ op: .boolean }
	p := BranchPlan{ steps: [BranchStep{ op: .branch }, b, branch_int(0, 0, 100), b,
		branch_int(1, 0, 100)] }
	run := p.check(Settings{ seed: 1, budget: 11 }, fn (_ []BranchValue) Verdict { return .pass })!
	assert branch_key(run.trace.last().draws) == 'true,51,true,15'
}
