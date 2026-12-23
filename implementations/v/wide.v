module main

import math.big
import hegel

fn wide_value(x big.Integer) string {
	text := x.str()
	if x.bit_len() < 64 { return text }
	return '["integer","' + text + '"]'
}

fn wide_event(g hegel.WideIntegers, x big.Integer, phase string, verdict string) string {
	bounds := '"min_value":' + wide_value(g.low) + ',"max_value":' + wide_value(g.high)
	value := wide_value(x)
	return '{"phase":"' + phase + '","verdict":"' + verdict + '","draws":[' + value + '],"choice_nodes":[{"type":"integer","value":' + value + ',"was_forced":false,"constraints":{' + bounds + ',"shrink_towards":0,"weights":null}}]}'
}

fn wide_run(s hegel.Settings, low string, high string) !string {
	g := hegel.WideIntegers{ low: big.integer_from_string(low)!, high: big.integer_from_string(high)! }
	if g.low.str() != low || g.high.str() != high { return error('invalid bounds') }
	mut trace := []string{}
	for value in g.generate(s)! {
		trace << wide_event(g, value, 'generate', 'pass')
	}
	return '{"trace":[' + trace.join(',') + '],"result":{"status":"pass"}}'
}

fn wide_replay(p Object, blob string) !string {
	if 'fail_at' !in p { return error('missing failure predicate') }
	lo := big.integer_from_string(number(p['lo']!)!)!
	hi := big.integer_from_string(number(p['hi']!)!)!
	g := hegel.WideIntegers{ low: lo, high: hi }
	x := g.inspect(blob)!
	if 'even_only' in p && p['even_only']!.bool() && x.get_bit(0) { return error('rejected') }
	if 'multiple_of' in p {
		divisor := big.integer_from_string(number(p['multiple_of']!)!)!
		if divisor <= big.zero_int || x % divisor != big.zero_int { return error('rejected') }
	}
	start := big.integer_from_string(number(p['fail_at']!)!)!
	end := if 'fail_through' in p {
		big.integer_from_string(number(p['fail_through']!)!)!
	} else {
		hi
	}
	verdict := if start <= x && x <= end { 'fail' } else { 'pass' }
	return '{"event":' + wide_event(g, x, 'final', verdict) + ',"blob":"' + g.blob(x)! + '"}'
}
