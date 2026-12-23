module main

import math.big
import hegel

fn replay_sequence(p Object, counted bool, blob string) !string {
	if 'fail_at' !in p { return error('missing failure predicate') }
	lo := signed(p['lo']!)!
	hi := signed(p['hi']!)!
	start := big.integer_from_string(number(p['fail_at']!)!)!
	bounded := 'fail_through' in p
	last := if bounded { big.integer_from_string(number(p['fail_through']!)!)! } else { start }
	even := 'even_only' in p && p['even_only']!.bool()
	multiple := if 'multiple_of' in p { signed(p['multiple_of']!)! } else { i64(1) }
	if multiple < 1 { return error('invalid divisor') }
	// The sum and repaired threshold can exceed i64 even when all draws fit.
	property := fn [counted, even, multiple, start, bounded, last] (xs []i64) hegel.Verdict {
		mut value := big.zero_int
		if counted {
			value = big.integer_from_i64(xs[0])
		} else {
			for x in xs { value = value + big.integer_from_i64(x) }
		}
		if (even && value % big.integer_from_int(2) != big.zero_int)
			|| (multiple > 1 && value % big.integer_from_i64(multiple) != big.zero_int) {
			return .reject
		}
		if value >= start && (!bounded || value <= last) { return .fail }
		return .pass
	}
	e := if counted {
		g := hegel.Counted{ low: lo, high: hi, sized: 'sized' in p && p['sized']!.bool() }
		g.inspect(blob, property)!
	} else {
		minimum := signed(p['minimum']!)!
		maximum := signed(p['maximum']!)!
		if minimum < 0 || minimum > maximum || maximum > 1024 { return error('invalid list size') }
		g := hegel.Series{ kind: .list, low: lo, high: hi, minimum: int(minimum), maximum: int(maximum) }
		g.inspect_list(blob, property)!
	}
	if e.verdict !in [.fail, .pass] { return error('did not reproduce') }
	values := '[' + e.draws.map(integer(it)).join(',') + ']'
	wire := if counted { values } else { '[' + values + ']' }
	return '{"event":' + event_with_draws(e, wire) + ',"blob":"' + hegel.encode(e.nodes)! + '"}'
}
