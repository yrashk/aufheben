module main

import hegel

fn counted_run(s hegel.Settings, p Object) !string {
	g := hegel.Counted{ low: signed(p['lo']!)!, high: signed(p['hi']!)!, sized: 'sized' in p && p['sized']!.bool() }
	even := 'even_only' in p && p['even_only']!.bool()
	divisor := if 'multiple_of' in p { signed(p['multiple_of']!)! } else { i64(1) }
	if divisor <= 0 { return error('invalid divisor') }
	threshold := 'fail_at' in p
	start := if threshold { signed(p['fail_at']!)! } else { i64(0) }
	last := if 'fail_through' in p { signed(p['fail_through']!)! } else { g.high }
	return response(g.check(s, fn [even, divisor, threshold, start, last] (n i64) hegel.Verdict {
		if (even && n % 2 != 0) || n % divisor != 0 { return .reject }
		if threshold && n >= start && n <= last { return .fail }
		return .pass
	})!)
}
