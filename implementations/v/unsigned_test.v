module main

fn test_unsigned_tag_boundary() ! {
	req := decode_json('{"program":{"kind":"dependent","lo":9223372036854775807,"hi":["integer","9223372036854775808"]},"seed":1,"budget":5}')!
	out := execute(req)!
	assert out.contains('"draws":[9223372036854775807,["integer","9223372036854775808"],["integer","9223372036854775808"]]')
	assert out.contains('"min_value":9223372036854775807,"max_value":["integer","9223372036854775808"]')
}

fn test_unsupported_unsigned_inputs() ! {
	for fields in ['"lo":-1,"hi":["integer","9223372036854775808"]',
		'"lo":0,"hi":["integer","18446744073709551616"]',
		'"lo":0,"hi":["integer","18446744073709551615"],"fail_at":0'] {
		req := decode_json('{"program":{"kind":"integer",' + fields + '},"seed":42}')!
		if _ := execute(req) {
			assert false
		}
	}
}
