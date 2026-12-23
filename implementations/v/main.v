module main

import os
import json2
import hegel

type Object = map[string]json2.Any

// json2.Any prefers f64 even for integers. Preserve the lexical spelling
// before decoding, including untagged numbers above the exact f64 range.
fn protect_numbers(input string) string {
	mut out := []u8{cap: input.len}
	mut quoted := false
	mut i := 0
	for i < input.len {
		b := input[i]
		if quoted && b == 92 && i + 1 < input.len {
			out << input[i..i + 2].bytes()
			i += 2
			continue
		}
		if b == 34 { quoted = !quoted }
		if !quoted && (b == 45 || b.is_digit()) {
			start := i
			i++
			for i < input.len && (input[i].is_digit() || input[i] in [u8(45), 43, 46, 69, 101]) {
				i++
			}
			if input[start..i].contains_any('.eE') {
				out << u8(34)
				out << decimal_token(input[start..i]).bytes()
				out << u8(34)
				continue
			}
			if i - start >= 16 { out << u8(34) }
			out << input[start..i].bytes()
			if i - start >= 16 { out << u8(34) }
			continue
		}
		out << b
		i++
	}
	return out.bytestr()
}

fn decode_json(input string) !Object {
	return json2.decode[json2.Any](protect_numbers(input))!.as_map()
}

fn number(v json2.Any) !string {
	if v is []json2.Any {
		if v.len != 2 || v[0].str() != 'integer' { return error('invalid number tag') }
		return v[1].str()
	}
	if v is f64 && v == f64(i64(v)) { return i64(v).str() }
	if v !is string { return error('invalid integer') }
	return v.str()
}

fn signed(v json2.Any) !i64 {
	s := number(v)!
	x := s.i64()
	if x.str() != s { return error('outside signed 64-bit range') }
	return x
}

fn integer(x i64) string {
	if x == min_i64 { return '["integer","-9223372036854775808"]' }
	return x.str()
}

fn node(n hegel.Choice) string {
	if u := n.unsigned { return unsigned_node(u) }
	if n.flag {
		return '{"type":"boolean","value":' + (n.value != 0).str() + ',"was_forced":' + n.forced.str() + ',"constraints":{"p":' + float_wire(n.p) + '}}'
	}
	return '{"type":"integer","value":' + integer(n.value) + ',"was_forced":false,"constraints":{"min_value":' + integer(n.low) + ',"max_value":' + integer(n.high) + ',"shrink_towards":0,"weights":null}}'
}

fn draws(e hegel.Event) string {
	if e.nodes.len > 0 && e.nodes[0].flag { return '[' + (e.draws[0] != 0).str() + ']' }
	return '[' + e.draws.map(integer(it)).join(',') + ']'
}

fn event(e hegel.Event) string {
	return event_with_draws(e, draws(e))
}

fn event_with_draws(e hegel.Event, values string) string {
	nodes := if e.phase == .unreported {
		'null'
	} else {
		'[' + e.nodes.map(node(it)).join(',') + ']'
	}
	accepted := if e.phase == .shrink { ',"accepted":' + e.accepted.str() } else { '' }
	return '{"phase":"' + e.phase.str() + '","verdict":"' + e.verdict.str() + '","draws":' + values + ',"choice_nodes":' + nodes + accepted + '}'
}

fn response(r hegel.Report) string {
	extra := match r.status {
		.fail { ',"draws":' + draws(r.trace.last()) + ',"blob":"' + r.blob + '"' }
		.health_check { ',"check":"filter_too_much"' }
		else { '' }
	}
	return '{"trace":[' + r.trace.map(event(it)).join(',') + '],"result":{"status":"' + r.status.str() + '"' + extra + '}}'
}

fn execute(req Object) !string {
	p := req['program']!.as_map()
	kind := p['kind']!.str()
	op := (req['op'] or { json2.Any('run') }).str()
	if op !in ['run', 'replay'] { return error('invalid operation') }
	seed := if op == 'run' { number(req['seed']!)! } else { '0' }
	if seed.u64().str() != seed { return error('invalid seed') }
	budget := if 'budget' in req { req['budget']!.int() } else { 32 }
	if budget < 1 || budget > 100000 { return error('invalid budget') }
	s := hegel.Settings{ seed: seed.u64(), budget: budget, suppress_filter: (p['suppress_filter'] or { json2.Any(false) }).bool() }
	if op in ['run', 'replay'] && kind in ['ipv4', 'ipv6', 'uuid'] { return address_run(s, p, kind, req, op)! }
	if op in ['run', 'replay'] && kind == 'float' { return float_run(s, p, req, op)! }
	if op == 'replay' && kind == 'tree' { return tree_replay(shape(p)!, req['blob']!.str())! }
	if kind == 'streams' { return branch_request(s,p,req,op)! }
	if op == 'run' && 'fail_at' !in p && kind in ['tree', 'branch', 'tuple', 'sequence', 'unique', 'set'] { return composition(s, p)! }
	if kind in ['counted', 'counted-sum'] && op == 'run' { return counted_run(s, p)! }
	if op == 'replay' && kind == 'integer' { return wide_request(s,p,req,op)! }
	if op == 'run' && kind == 'list' && 'fail_at' in p { return list_run(s, p)! }
	if op == 'replay' && kind in ['list', 'counted', 'counted-sum'] {
		return replay_sequence(p, kind != 'list', req['blob']!.str())!
	}
	if kind in ['binary', 'text', 'characters'] { return sized_run(s, p, kind, op, req)! }
	if kind in ['boolean', 'weighted'] && op == 'run' {
		prob := if kind == 'boolean' { 0.5 } else { p['p']!.f64() }
		return response(hegel.booleans(s, prob)!)
	}
	if op == 'run' && (kind == 'integer' || (kind == 'dependent' && 'fail_at' !in p)) {
		lo := number(p['lo']!)!
		hi := number(p['hi']!)!
		if lo.i64().str() != lo || hi.i64().str() != hi {
			if lo.u64().str() == lo && hi.u64().str() == hi && 'fail_at' !in p && 'multiple_of' !in p && 'even_only' !in p {
				return unsigned_run(s, p, kind == 'dependent')!
			}
			if kind == 'integer' { return wide_request(s,p,req,op)! }
			if 'multiple_of' !in p && 'even_only' !in p { return wide_dependent(s, p)! }
		}
	}
	if op == 'run' && 'fail_at' !in p && kind in ['list', 'dependent', 'filter', 'flatmap',
		'subsequence', 'permutation', 'dict'] {
		return series(s, p, kind)!
	}
	if kind !in ['integer', 'affine'] { return error('unsupported program') }
	g := hegel.Integers{
		low:    signed(p['lo']!)!
		high:   signed(p['hi']!)!
		scale:  if kind == 'affine' { signed(p['scale']!)! } else { 1 }
		offset: if kind == 'affine' { signed(p['offset']!)! } else { 0 }
	}
	even := (p['even_only'] or { json2.Any(false) }).bool()
	multiple := if 'multiple_of' in p { signed(p['multiple_of']!)! } else { i64(1) }
	if multiple < 1 { return error('invalid divisor') }
	threshold := 'fail_at' in p
	start := if threshold { signed(p['fail_at']!)! } else { i64(0) }
	end := if 'fail_through' in p { signed(p['fail_through']!)! } else { max_i64 }
	predicate := fn [even, multiple, threshold, start, end] (x i64) hegel.Verdict {
		if (even && x % 2 != 0) || x % multiple != 0 { return .reject }
		if threshold && x >= start && x <= end { return .fail }
		return .pass
	}
	if op == 'replay' {
		if !threshold { return error('missing failure predicate') }
		e := g.inspect(req['blob']!.str(), predicate)!
		if e.verdict !in [.fail, .pass] { return error('did not reproduce') }
		return '{"event":' + event(e) + ',"blob":"' + hegel.encode(e.nodes)! + '"}'
	}
	return response(g.check(s, predicate)!)
}

fn series(s hegel.Settings, p Object, kind string) !string {
	k := match kind {
		'list' { hegel.Kind.list }
		'filter' { hegel.Kind.filter }
		'flatmap' { hegel.Kind.flatmap }
		'permutation' { hegel.Kind.permutation }
		'subsequence' { hegel.Kind.subsequence }
		'dict' { hegel.Kind.dict }
		else { hegel.Kind.dependent }
	}
	values := if 'values' in p {
		p['values']!.as_array().map(json2.encode(it))
	} else {
		[]string{}
	}
	g := hegel.Series{
		kind:    k
		low:     if 'lo' in p { signed(p['lo']!)! } else { 0 }
		high:    if 'hi' in p {
			signed(p['hi']!)!
		} else {
			1
		}
		minimum: if 'minimum' in p { p['minimum']!.int() } else { 0 }
		maximum: if 'maximum' in p { p['maximum']!.int() } else { 0 }
		divisor: if 'divisor' in p { signed(p['divisor']!)! } else { 0 }
		values:  values
	}
	r := g.generate(s)!
	mut trace := []string{}
	for e in r.trace {
		xs := e.draws
		draw := match k {
			.flatmap { '[[' + xs[0].str() + ',[' + xs[1..].map((it != 0).str()).join(',') + ']]]' }
			.flags { '[[' + xs.map((it != 0).str()).join(',') + ']]' }
			.sample, .permutation, .subsequence { '[[' + xs.map(values[int(it)]).join(',') + ']]' }
			.dict {
				mut pairs := []string{}
				for i := 0; i < xs.len; i += 2 {
					pairs << values[int(xs[i])] + ':' + (xs[i + 1] != 0).str()
				}
				'[{' + pairs.join(',') + '}]'
			}
			.list { '[[' + xs.map(integer(it)).join(',') + ']]' }
			else { '[' + xs.map(integer(it)).join(',') + ']' }
		}
		trace << '{"phase":"generate","verdict":"' + e.verdict.str() + '","draws":' + draw + ',"choice_nodes":[' + e.nodes.map(node(it)).join(',') + ']}'
	}
	status := if r.status == .health_check {
		'"health_check","check":"filter_too_much"'
	} else {
		'"' + r.status.str() + '"'
	}
	return '{"trace":[' + trace.join(',') + '],"result":{"status":' + status + '}}'
}

fn main() {
	if os.args.len > 1 {
		verify(os.args[1]) or {
			eprintln(err)
			exit(1)
		}
		return
	}
	for {
		line := os.get_raw_line()
		if line == '' { break }
		req := decode_json(line) or {
			println('{"error":"invalid JSON"}')
			continue
		}
		println(execute(req) or { '{"error":' + json2.encode(err.msg()) + '}' })
	}
}
