module main

import json2
import hegel

fn scalar_atom(x json2.Any) !hegel.Atom {
	if x is string { return x }
	if x is bool { return x }
	return signed(x)!
}

fn shape(p Object) !hegel.Shape {
	kind := match p['kind']!.str() {
		'integer' { hegel.ShapeKind.integer }
		'tree' { hegel.ShapeKind.tree }
		'affine' { hegel.ShapeKind.affine }
		'boolean', 'weighted' { hegel.ShapeKind.boolean }
		'constant' { hegel.ShapeKind.constant }
		'sample' { hegel.ShapeKind.sample }
		'branch' { hegel.ShapeKind.branch }
		'tuple' { hegel.ShapeKind.tuple }
		'sequence' { hegel.ShapeKind.sequence }
		'unique' { hegel.ShapeKind.unique }
		'set' { hegel.ShapeKind.set }
		else { return error('unsupported element') }
	}
	if kind == .integer {
		high := number(p['hi']!)!
		if high.i64().str() != high {
			low := number(p['lo']!)!
			if low.u64().str() != low || high.u64().str() != high {
				return error('unsupported wide interval')
			}
			return hegel.Shape{ unsigned: hegel.Unsigned{ low: low.u64(), high: high.u64() } }
		}
	}
	lo := if 'lo' in p { signed(p['lo']!)! } else { i64(0) }
	hi := if 'hi' in p { signed(p['hi']!)! } else { i64(0) }
	mut parts := []hegel.Shape{}
	mut values := []hegel.Atom{}
	match kind {
		.tuple, .branch {
			for part in p['parts']!.as_array() { parts << shape(part.as_map())! }
		}
		.constant { values << scalar_atom(p['value']!)! }
		.sample {
			for v in p['values']!.as_array() { values << scalar_atom(v)! }
		}
		.sequence { parts << shape(p['element']!.as_map())! }
		.set, .unique { parts << hegel.Shape{ low: lo, high: hi } }
		else {}
	}
	return hegel.Shape{
		kind:    kind
		probability: if p['kind']!.str() == 'weighted' { p['p']!.f64() } else { 0.5 }
		depth:   if kind == .tree { p['depth']!.int() } else { 0 }
		leaves:  if kind == .tree { p['leaves']!.int() } else { 0 }
		low:     lo
		high:    hi
		parts:   parts
		values:  values
		scale:   if kind == .affine { signed(p['scale']!)! } else { 1 }
		offset:  if kind == .affine { signed(p['offset']!)! } else { 0 }
		minimum: if 'minimum' in p { p['minimum']!.int() } else { 0 }
		maximum: if 'maximum' in p { p['maximum']!.int() } else { 0 }
	}
}

fn render_value(x hegel.Value) string {
	if x.kind == .set {
		mut xs := x.items.map(it.atom as i64)
		xs.sort()
		return '["set",[' + xs.map(integer(it)).join(',') + ']]'
	}
	if x.kind in [.tuple, .sequence, .unique] {
		return '[' + x.items.map(render_value(it)).join(',') + ']'
	}
	atom := x.atom
	return match atom {
		bool { atom.str() }
		i64 { integer(atom) }
		u64 { unsigned_value(atom) }
		string { json2.encode(atom) }
	}
}

fn composition(s hegel.Settings, p Object) !string {
	g := shape(p)!
	r := g.generate(s)!
	mut trace := []string{}
	for e in r.trace {
		vals := if e.interrupted { '[]' } else { '[' + render_value(e.draw) + ']' }
		trace << event_with_draws(hegel.Event{
			nodes:   e.choices
			verdict: if e.interrupted {
				hegel.Verdict.interrupted
			} else {
				hegel.Verdict.pass
			}
		}, vals)
	}
	status := if r.status == .health_check {
		'"health_check","check":"filter_too_much"'
	} else {
		'"' + r.status.str() + '"'
	}
	return '{"trace":[' + trace.join(',') + '],"result":{"status":' + status + '}}'
}

fn tree_replay(g hegel.Shape, blob string) !string {
	t := g.replay_tree(blob)!
	e := event_with_draws(hegel.Event{ phase: .final, verdict: .fail, nodes: t.choices }, '[' + render_value(t.draw) + ']')
	return '{"event":' + e + ',"blob":"' + hegel.encode(t.choices)! + '"}'
}
