module main

import math.big
import hegel

fn sequence_property(p Object, counted bool) !hegel.ListProperty {
	if 'fail_at' !in p { return error('missing failure predicate') }
	start := big.integer_from_string(number(p['fail_at']!)!)!
	bounded := 'fail_through' in p
	last := if bounded { big.integer_from_string(number(p['fail_through']!)!)! } else { start }
	even := 'even_only' in p && p['even_only']!.bool()
	multiple := if 'multiple_of' in p { signed(p['multiple_of']!)! } else { i64(1) }
	if multiple < 1 { return error('invalid divisor') }
	// The sum and repaired threshold can exceed i64 even when all draws fit.
	sum_readings := counted && p['kind']!.str() == 'counted-sum'
	return fn [counted, sum_readings, even, multiple, start, bounded, last] (xs []i64) hegel.Verdict {
		mut value := big.zero_int
		if counted && !sum_readings {
			value = big.integer_from_i64(xs[0])
		} else {
			start_index := if sum_readings { 1 } else { 0 }
			for x in xs[start_index..] { value = value + big.integer_from_i64(x) }
		}
		if (even && value % big.integer_from_int(2) != big.zero_int)
			|| (multiple > 1 && value % big.integer_from_i64(multiple) != big.zero_int) {
			return .reject
		}
		if value >= start && (!bounded || value <= last) { return .fail }
		return .pass
	}
}

fn list_spec(p Object) !hegel.Series {
	minimum := signed(p['minimum']!)!
	maximum := signed(p['maximum']!)!
	if minimum < 0 || minimum > maximum || maximum > 1024 { return error('invalid list size') }
	return hegel.Series{ kind: .list, low: signed(p['lo']!)!, high: signed(p['hi']!)!, minimum: int(minimum), maximum: int(maximum) }
}

fn replay_sequence(p Object, counted bool, blob string) !string {
	property := sequence_property(p, counted)!
	lo := signed(p['lo']!)!
	hi := signed(p['hi']!)!
	e := if counted {
		g := hegel.Counted{ low: lo, high: hi, sized: 'sized' in p && p['sized']!.bool() }
		g.inspect(blob, property)!
	} else {
		g := list_spec(p)!
		g.inspect_list(blob, property)!
	}
	if e.verdict !in [.fail, .pass] { return error('did not reproduce') }
	values := '[' + e.draws.map(integer(it)).join(',') + ']'
	wire := if counted { values } else { '[' + values + ']' }
	return '{"event":' + event_with_draws(e, wire) + ',"blob":"' + hegel.encode(e.nodes)! + '"}'
}

fn list_draws(e hegel.Event) string {
	if e.verdict == .interrupted { return '[]' }
	return '[[' + e.draws.map(integer(it)).join(',') + ']]'
}

fn list_run(s hegel.Settings, p Object) !string {
	g := list_spec(p)!
	r := g.check_list(s, sequence_property(p, false)!)!
	extra := match r.status {
		.fail { ',"draws":' + list_draws(r.trace.last()) + ',"blob":"' + r.blob + '"' }
		.health_check { ',"check":"filter_too_much"' }
		else { '' }
	}
	return '{"trace":[' + r.trace.map(event_with_draws(it, list_draws(it))).join(',') + '],"result":{"status":"' + r.status.str() + '"' + extra + '}}'
}
