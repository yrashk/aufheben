module main

fn test_unsigned_tag_boundary() ! {
	req := decode_json('{"program":{"kind":"dependent","lo":9223372036854775807,"hi":["integer","9223372036854775808"]},"seed":1,"budget":5}')!
	out := execute(req)!
	assert out.contains('"draws":[9223372036854775807,["integer","9223372036854775808"],["integer","9223372036854775808"]]')
	assert out.contains('"min_value":9223372036854775807,"max_value":["integer","9223372036854775808"]')
}

fn test_unsupported_shrink_distance() ! {
	for fields in ['"lo":0,"hi":["integer","18446744073709551616"],"fail_at":0',
		'"lo":0,"hi":["integer","18446744073709551615"],"fail_at":0'] {
		req := decode_json('{"program":{"kind":"integer",' + fields + '},"seed":42}')!
		if _ := execute(req) {
			assert false
		}
	}
}

fn test_nested_unsigned_tuple_boundary() ! {
	req := decode_json('{"program":{"kind":"tuple","parts":[{"kind":"integer","lo":-1,"hi":-1},{"kind":"tuple","parts":[{"kind":"integer","lo":["integer","18446744073709551615"],"hi":["integer","18446744073709551615"]}]}]},"seed":1,"budget":2}')!
	out := execute(req)!
	assert out.contains('"draws":[[-1,[["integer","18446744073709551615"]]]]')
	assert out.contains('"value":["integer","18446744073709551615"]')
}
