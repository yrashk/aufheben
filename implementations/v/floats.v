module main

import hegel
import math
import math.bits
import strconv

#include <stdlib.h>

fn C.strtod(&char, &&char) f64

// Keep the decimal precision of the original token, including subnormals.
fn decimal(x string) f64 {
	return C.strtod(&char(x.str), unsafe { nil })
}

fn float_wire(x f64) string {
	b := bits.f64_bits(x)
	if math.is_nan(x) || math.is_inf(x, 0) || b == (u64(1) << 63) {
		return '["float",' + unsigned_value(b) + ']'
	}
	return strconv.f64_to_str(x, 18)
}

fn float_endpoint(p Object, name string, width int, fallback f64) !f64 {
	x := if name in p { decimal(p[name]!.str()) } else { fallback }
	if !(p[name + '_open'] or { return x }).bool() { return x }
	if math.is_inf(x, 0) { return error('missing open endpoint') }
	if width == 32 { return f64(math.nextafter32(f32(x), f32(-fallback))) }
	return math.nextafter(x, -fallback)
}

fn float_run(s hegel.Settings, p Object, req Object, op string) !string {
	width := p['width']!.int()
	g := hegel.Floats{
		width:          width
		low:            float_endpoint(p, 'lo', width, math.inf(-1))!
		high:           float_endpoint(p, 'hi', width, math.inf(1))!
		allow_nan:      if 'allow_nan' in p { p['allow_nan']!.bool() } else { none }
		allow_infinity: if 'allow_infinity' in p { p['allow_infinity']!.bool() } else { none }
		minimum:        if 'snm' in p { decimal(p['snm']!.str()) } else { none }
	}
	d := g.domain()!
	constraints := '{"min_value":' + float_wire(d.low) + ',"max_value":' + float_wire(d.high) + ',"allow_nan":' + d.nan_ok.str() + ',"allow_infinity":' + d.inf_ok.str() + ',"smallest_nonzero_magnitude":' + float_wire(d.minimum) + '}'
	if op == 'replay' {
		t, blob := d.replay(req['blob']!.str())!
		return '{"event":' + float_event(t, constraints, 'final', 'fail') + ',"blob":"' + blob + '"}'
	}
	mut trace := []string{}
	for t in d.generate(s)! {
		trace << float_event(t, constraints, 'generate', 'pass')
	}
	return '{"trace":[' + trace.join(',') + '],"result":{"status":"pass"}}'
}

fn decimal_token(token string) string {
	x := decimal(token)
	if bits.f64_bits(x) == (u64(1) << 63) { return '-0.0' }
	return strconv.f64_to_str(x, 18)
}

fn float_event(t hegel.FloatTrial, constraints string, phase string, verdict string) string {
	b := bits.f64_bits(t.value)
	n := '{"type":"float","value":' + float_wire(t.raw) + ',"constraints":' + constraints + ',"was_forced":false}'
	return '{"phase":"${phase}","verdict":"${verdict}","draws":[["f64","${b:016x}"]],"choice_nodes":[' + n + ']}'
}
