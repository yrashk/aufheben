module main

import hegel

fn counted_run(s hegel.Settings, p Object) !string {
	g := hegel.Counted{ low: signed(p['lo']!)!, high: signed(p['hi']!)!, sized: 'sized' in p && p['sized']!.bool() }
	even := 'even_only' in p && p['even_only']!.bool()
	divisor := if 'multiple_of' in p { signed(p['multiple_of']!)! } else { i64(1) }
	if divisor <= 0 { return error('invalid divisor') }
	threshold := 'fail_at' in p
	start := if threshold { signed(p['fail_at']!)! } else { i64(0) }
	total := p['kind']!.str() == 'counted-sum'
	last := if 'fail_through' in p { signed(p['fail_through']!)! } else if total { i64(max_i64) } else { g.high }
	if total {
		shrink := p['shrink']!
		if shrink !is bool || (shrink.bool() && start != 0 && (start != 1 || divisor != 1 || even)) || !threshold || start < 0 || last < start {
			return error('invalid total settings')
		}
	}
	property := fn [even, divisor, threshold, start, last] (n i64) hegel.Verdict {
		if (even && n % 2 != 0) || n % divisor != 0 { return .reject }
		if threshold && n >= start && n <= last { return .fail }
		return .pass
	}
	if total && p['shrink']!.bool() {
		if start == 1 { return response(g.check_unit_total(s, property)!) }
		return response(g.check_empty_total(s, property)!)
	}
	if total { return response(g.check_total(s, property)!) }
	return response(g.check(s, property)!)
}
