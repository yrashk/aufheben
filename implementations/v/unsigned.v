module main

import hegel

fn unsigned_value(x u64) string {
	return if x <= u64(max_i64) { x.str() } else { '["integer","' + x.str() + '"]' }
}

fn unsigned_node(n hegel.UnsignedChoice) string {
	x := unsigned_value(n.value)
	return '{"type":"integer","value":' + x + ',"was_forced":false,"constraints":{"min_value":' + unsigned_value(n.low) + ',"max_value":' + unsigned_value(n.high) + ',"shrink_towards":0,"weights":null}}'
}

fn unsigned_run(s hegel.Settings, p Object, dependent bool) !string {
	lo := number(p['lo']!)!
	hi := number(p['hi']!)!
	if lo.u64().str() != lo || hi.u64().str() != hi { return error('unsupported program') }
	g := hegel.Unsigned{ low: lo.u64(), high: hi.u64() }
	mut trace := []string{}
	for row in g.generate(s, dependent)! {
		mut values := []string{}
		mut nodes := []string{}
		for n in row {
			x := unsigned_value(n.value)
			values << x
			nodes << unsigned_node(n)
		}
		trace << '{"phase":"generate","verdict":"pass","draws":[' + values.join(',') + '],"choice_nodes":[' + nodes.join(',') + ']}'
	}
	return '{"trace":[' + trace.join(',') + '],"result":{"status":"pass"}}'
}
