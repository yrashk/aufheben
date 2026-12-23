module main

import math.big
import hegel

fn wide_value(x big.Integer) string {
	text := x.str()
	if x.bit_len() < 64 { return text }
	return '["integer","' + text + '"]'
}

fn wide_run(s hegel.Settings, low string, high string) !string {
	g := hegel.WideIntegers{ low: big.integer_from_string(low)!, high: big.integer_from_string(high)! }
	if g.low.str() != low || g.high.str() != high { return error('invalid bounds') }
	bounds := '"min_value":' + wide_value(g.low) + ',"max_value":' + wide_value(g.high)
	mut trace := []string{}
	for value in g.generate(s)! {
		x := wide_value(value)
		trace << '{"phase":"generate","verdict":"pass","draws":[' + x + '],"choice_nodes":[{"type":"integer","value":' + x + ',"was_forced":false,"constraints":{' + bounds + ',"shrink_towards":0,"weights":null}}]}'
	}
	return '{"trace":[' + trace.join(',') + '],"result":{"status":"pass"}}'
}
