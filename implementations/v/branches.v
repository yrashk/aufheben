module main

import math.big
import hegel

fn branch_value(x hegel.BranchValue) string {
	return match x {
		bool { x.str() }
		big.Integer { wide_value(x) }
	}
}

fn branch_node(step hegel.BranchStep, value string) string {
	if step.op == .boolean {
		return '{"type":"boolean","value":' + value + ',"was_forced":false,"constraints":{"p":0.5}}'
	}
	return '{"type":"integer","value":' + value + ',"was_forced":false,"constraints":{"min_value":' + wide_value(step.bounds.low) + ',"max_value":' + wide_value(step.bounds.high) + ',"shrink_towards":0,"weights":null}}'
}

fn branch_spans(flag bool, index int, end int) string {
	a, b := if flag {
		'11831254163728645249', '14264759746430117512'
	} else {
		'12151622342271564127', '4292566895643532246'
	}
	suffix := '",' + index.str() + ',' + end.str() + ',false]'
	return '["' + a + suffix + ',["' + b + suffix
}

fn child_node(nodes []string, spans []string) string {
	return '{"type":"clone","value":[' + nodes.join(',') + '],"was_forced":false,"constraints":{"spans":[' + spans.join(',') + ']}}'
}

fn branch_nodes(p hegel.BranchPlan, e hegel.BranchTrial) string {
	if e.phase == .unreported { return 'null' }
	if e.verdict == .interrupted {
		mut child := child_node([], if e.depth == p.steps.len - 1 {
			[branch_spans(false, 0, 0)]
		} else {
			[]string{}
		})
		for _ in 1 .. e.depth { child = child_node([child], []) }
		return '[' + child + ']'
	}
	mut values := [][]string{len: 1}
	mut spans := [][]string{len: 1}
	mut owners := []int{}
	mut positions := []int{}
	mut cursor := 0
	for step in p.steps {
		i := step.source
		start := values[i].len
		if step.op == .branch {
			owners << i
			positions << start
			values[i] << ''
			values << []string{}
			spans << []string{}
		} else {
			if i > 0 { spans[i] << branch_spans(step.op == .boolean, start, start + 1) }
			values[i] << branch_node(step, branch_value(e.draws[cursor]))
			cursor++
		}
	}
	for i := owners.len - 1; i >= 0; i-- {
		values[owners[i]][positions[i]] = child_node(values[i + 1], spans[i + 1])
	}
	return '[' + values[0].join(',') + ']'
}

fn branch_event(plan hegel.BranchPlan, e hegel.BranchTrial) string {
	accepted := if e.phase == .shrink { ',"accepted":' + e.accepted.str() } else { '' }
	return '{"phase":"' + e.phase.str() + '","verdict":"' + e.verdict.str() + '","draws":[' + e.draws.map(branch_value(it)).join(',') + '],"choice_nodes":' + branch_nodes(plan, e) + accepted + '}'
}

fn branch_request(s hegel.Settings, p Object, req Object, op string) !string {
	mut steps := []hegel.BranchStep{}
	for item in p['steps']!.as_array() {
		a := item.as_array()
		if a.len != 2 && a.len != 4 { return error('invalid step') }
		source := a[1].int()
		match a[0].str() {
			'clone' { steps << hegel.BranchStep{ source: source, op: .branch } }
			'boolean' { steps << hegel.BranchStep{ source: source, op: .boolean } }
			'int' {
				lo := if a.len == 4 {
					big.integer_from_string(number(a[2])!)!
				} else {
					wide_number(p, 'lo')!
				}
				hi := if a.len == 4 {
					big.integer_from_string(number(a[3])!)!
				} else {
					wide_number(p, 'hi')!
				}
				steps << hegel.BranchStep{ source: source, op: .integer, bounds: hegel.WideIntegers{ low: lo, high: hi } }
			}
			else { return error('invalid step type') }
		}
	}
	plan := hegel.BranchPlan{ steps: steps, shrink: 'shrink' in p && p['shrink']!.bool() }
	threshold := 'fail_at' in p
	bounded := 'fail_through' in p
	start := if threshold { wide_number(p, 'fail_at')! } else { big.zero_int }
	end := if bounded { wide_number(p, 'fail_through')! } else { big.zero_int }
	property := fn [threshold, bounded, start, end] (draws []hegel.BranchValue) hegel.Verdict {
		if !threshold { return .pass }
		mut sum := big.zero_int
		for x in draws {
			match x {
				bool {
					if x { sum += big.one_int }
				}
				big.Integer { sum += x }
			}
		}
		if sum >= start && (!bounded || sum <= end) { return .fail }
		return .pass
	}
	if op == 'replay' {
		if !threshold { return error('missing predicate') }
		r := plan.replay(req['blob']!.str(), property)!
		return '{"event":' + branch_event(plan, r.trace[0]) + ',"blob":"' + r.blob + '"}'
	}
	r := plan.check(s, property)!
	extra := if r.status == .fail {
		',"draws":[' + r.trace.last().draws.map(branch_value(it)).join(',') + '],"blob":"' + r.blob + '"'
	} else {
		''
	}
	return '{"trace":[' + r.trace.map(branch_event(plan, it)).join(',') + '],"result":{"status":"' + r.status.str() + '"' + extra + '}}'
}
