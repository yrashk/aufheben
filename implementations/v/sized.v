module main

import hegel
import encoding.base64
import json2

fn sized_spec(p Object, kind string) !hegel.Sized {
	if kind == 'characters' {
		limit := match p['codec']!.str() {
			'ascii' { 127 }
			'latin-1', 'iso-8859-1' { 255 }
			'utf-8' { 0x10ffff }
			else { return error('unsupported program') }
		}
		return hegel.Sized{ minimum: 1, maximum: 1, low: p['min_codepoint']!.int(), high: p['max_codepoint']!.int(), include: p['include_characters']!.str(), exclude: p['exclude_characters']!.str(), limit: limit }
	}
	min_size, max_size := p['minimum']!.int(), p['maximum']!.int()
	if kind == 'text' && 'alphabet' in p && p['alphabet']! !is json2.Null {
		return hegel.Sized{ minimum: min_size, maximum: max_size, low: 1, high: 0, include: p['alphabet']!.str() }
	}
	return hegel.Sized{ minimum: min_size, maximum: max_size, bytes_only: kind == 'binary' }
}

fn sized_event(g hegel.SizedGenerator, value []u8, replay bool) string {
	typ := if g.spec.bytes_only { 'bytes' } else { 'string' }
	draw := if g.spec.bytes_only {
		'["bytes","' + base64.encode(value) + '"]'
	} else {
		json2.encode(value.bytestr())
	}
	bounds := '"min_size":' + g.spec.minimum.str() + ',"max_size":' + g.spec.maximum.str()
	ranges := if g.spec.bytes_only { '' } else { ',"intervals":' + json2.encode(g.intervals) }
	choice := if !g.spec.bytes_only && g.intervals.len == 0 {
		''
	} else {
		'{"type":"' + typ + '","value":' + draw + ',"was_forced":false,"constraints":{' + bounds + ranges + '}}'
	}
	prefix := if replay {
		'{"phase":"final","verdict":"fail"'
	} else {
		'{"phase":"generate","verdict":"pass"'
	}
	return prefix + ',"draws":[' + draw + '],"choice_nodes":[' + choice + ']}'
}

fn sized_run(s hegel.Settings, p Object, kind string, op string, req Object) !string {
	g := sized_spec(p, kind)!.prepare()!
	if op == 'replay' {
		value := g.replay(req['blob']!.str())!
		return '{"event":' + sized_event(g, value, true) + ',"blob":"' + g.blob(value)! + '"}'
	}
	mut events := []string{}
	for value in g.generate(s)! { events << sized_event(g, value, false) }
	return '{"trace":[' + events.join(',') + '],"result":{"status":"pass"}}'
}
