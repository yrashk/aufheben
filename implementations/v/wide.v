module main

import math.big
import hegel

fn wide_value(x big.Integer) string {
	text := x.str()
	if x.bit_len() < 64 { return text }
	return '["integer","' + text + '"]'
}

fn wide_event(g hegel.WideIntegers, trial hegel.WideTrial) string {
	value := wide_value(trial.value)
	bounds := '"min_value":' + wide_value(g.low) + ',"max_value":' + wide_value(g.high)
	nodes := if trial.phase == .unreported {
		'null'
	} else {
		'[{"type":"integer","value":' + value + ',"was_forced":false,"constraints":{' + bounds + ',"shrink_towards":0,"weights":null}}]'
	}
	accepted := if trial.phase == .shrink { ',"accepted":' + trial.accepted.str() } else { '' }
	return '{"phase":"' + trial.phase.str() + '","verdict":"' + trial.verdict.str() + '","draws":[' + value + '],"choice_nodes":' + nodes + accepted + '}'
}

fn wide_number(p Object, key string) !big.Integer {
	text := number(p[key]!)!
	x := big.integer_from_string(text)!
	if x.str() != text { return error('invalid integer') }
	return x
}

fn wide_request(s hegel.Settings, p Object, req Object, op string) !string {
	g := hegel.WideIntegers{ low: wide_number(p, 'lo')!, high: wide_number(p, 'hi')! }
	even := 'even_only' in p && p['even_only']!.bool()
	divisor := if 'multiple_of' in p { wide_number(p, 'multiple_of')! } else { big.one_int }
	if divisor <= big.zero_int { return error('invalid divisor') }
	threshold := 'fail_at' in p
	start := if threshold { wide_number(p, 'fail_at')! } else { g.low }
	end := if 'fail_through' in p { wide_number(p, 'fail_through')! } else { g.high }
	pred := fn [even, divisor, threshold, start, end] (x big.Integer) hegel.Verdict {
		if (even && x.get_bit(0)) || (divisor != big.one_int && x % divisor != big.zero_int) {
			return .reject
		}
		if threshold && x >= start && x <= end { return .fail }
		return .pass
	}
	if op == 'replay' {
		if !threshold { return error('missing failure predicate') }
		x := g.inspect(req['blob']!.str())!
		verdict := pred(x)
		if verdict == .reject { return error('rejected') }
		return '{"event":' + wide_event(g, hegel.WideTrial{ value: x, phase: .final, verdict: verdict }) + ',"blob":"' + g.blob(x)! + '"}'
	}
	r := g.check(s, pred)!
	extra := match r.status {
		.fail { ',"draws":[' + wide_value(r.trace.last().value) + '],"blob":"' + r.blob + '"' }
		.health_check { ',"check":"filter_too_much"' }
		else { '' }
	}
	return '{"trace":[' + r.trace.map(wide_event(g, it)).join(',') + '],"result":{"status":"' + r.status.str() + '"' + extra + '}}'
}

fn wide_dependent(s hegel.Settings, p Object) !string {
	g := hegel.WideIntegers{ low: wide_number(p, 'lo')!, high: wide_number(p, 'hi')! }
	mut trace := []string{}
	for row in g.dependent(s)! {
		mut values := []string{}
		mut nodes := []string{}
		for n in row {
			x := wide_value(n.value)
			values << x
			nodes << '{"type":"integer","value":' + x + ',"was_forced":false,"constraints":{"min_value":' + wide_value(n.low) + ',"max_value":' + wide_value(n.high) + ',"shrink_towards":0,"weights":null}}'
		}
		trace << '{"phase":"generate","verdict":"pass","draws":[' + values.join(',') + '],"choice_nodes":[' + nodes.join(',') + ']}'
	}
	return '{"trace":[' + trace.join(',') + '],"result":{"status":"pass"}}'
}
