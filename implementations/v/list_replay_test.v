module main

import hegel

fn test_fixed_pair_sum_survives_signed_boundaries() ! {
	for x in [i64(min_i64), i64(max_i64)] {
		node := hegel.Choice{ value: x }
		blob := hegel.encode([node, node])!
		thresholds := if x < 0 {
			['-18446744073709551616', '-18446744073709551615']
		} else {
			['18446744073709551614', '18446744073709551615']
		}
		for i, t in thresholds {
			request := '{"op":"replay","program":{"kind":"list","minimum":2,"maximum":2,"lo":' + integer(x) + ',"hi":' + integer(x) + ',"fail_at":["integer","' + t + '"]},"blob":"' + blob + '"}'
			result := decode_json(execute(decode_json(request)!)!)!
			e := result['event']!.as_map()
			assert e['verdict']!.str() == ['fail', 'pass'][i]
			assert result['blob']!.str() == blob
		}
	}
}

fn test_removed_predicate_cannot_reproduce() ! {
	for kind in ['integer', 'counted', 'list'] {
		req := decode_json('{"op":"replay","program":{"kind":"' + kind + '","minimum":1,"maximum":1,"lo":0,"hi":0},"blob":"AAEAAAAACgEAAAAA"}')!
		if _ := execute(req) {
			assert false
		}
	}
}

fn test_counted_sum_skips_count_and_trailing_choice() ! {
	for i, floor in [34, 35] {
		request := '{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":66,"sized":true,"multiple_of":17,"fail_at":' + floor.str() + '},"blob":"AXicY2EAAi5GIMEEoRghlCKEcgIABPcAlw=="}'
		result := decode_json(execute(decode_json(request)!)!)!
		assert result['event']!.as_map()['verdict']!.str() == ['fail', 'pass'][i]
		assert result['blob']!.str() == 'AXicY2YAAi5GIMEEoRghlCIAAlUASQ=='
	}
}
