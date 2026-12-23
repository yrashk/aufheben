module main

import hegel

fn address_run(s hegel.Settings, p Object, kind string, req Object, op string) !string {
	mut g := hegel.AddressGenerator{}
	if kind == 'uuid' {
		g = hegel.AddressGenerator{ kind: .uuid, version: p['version']!.int(), allow_nil: p['allow_nil']!.bool() }
	} else if kind == 'ipv6' {
		g = hegel.AddressGenerator{ kind: .ipv6, mixed: p['mixed']!.bool() }
	} else if 'base' in p {
		base := signed(p['base']!)!
		if base < 0 || base > max_u32 { return error('invalid IPv4 base') }
		g = hegel.AddressGenerator{ base: u32(base), prefix: p['prefix']!.int() }
	}
	if op == 'replay' {
		t := g.replay(req['blob']!.str())!
		return '{"event":' + address_event(t, 'final', 'fail') + ',"blob":"' + t.blob()! + '"}'
	}
	mut trace := []string{}
	for t in g.generate(s)! { trace << address_event(t, 'generate', 'pass') }
	return '{"trace":[' + trace.join(',') + '],"result":{"status":"pass"}}'
}

fn address_event(t hegel.AddressTrial, phase string, verdict string) string {
	mut nodes := []string{}
	for n in t.choices {
		nodes << if n.flag {
			node(hegel.Choice{ flag: true, p: 0.1, value: i64(n.bit) })
		} else {
			branch_node(hegel.BranchStep{ op: .integer, bounds: n.bounds }, wide_value(n.value))
		}
	}
	return '{"phase":"${phase}","verdict":"${verdict}","draws":["' + t.value + '"],"choice_nodes":[' + nodes.join(',') + ']}'
}
