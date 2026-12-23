module main

import os

// Verification is separate from execute. Each invocation receives only
// the seed, budget and program, or a program and a failure tape.
fn verify(path string) ! {
	mut runs, mut calls, mut replays, mut skipped := 0, 0, 0, 0
	for file in os.walk_ext(path, '.json') {
		doc := decode_json(os.read_file(file)!)!
		settings := doc['settings']!.as_map()
		for i, item in doc['runs']!.as_array() {
			run := item.as_map()
			mut req := Object{}
			req['program'] = run['program']!
			req['seed'] = run['seed']!
			req['budget'] = run['budget'] or { settings['test_cases']! }
			raw := execute(req) or {
				if err.msg() in ['unsupported program', 'unsupported element',
					'outside signed 64-bit range', 'shrink distance too large'] {
					result := run['result']!.as_map()
					if run['program']!.as_map()['kind']!.str() == 'list' && result['status']!.str() == 'fail' {
						verify_replay(run, result, file, i)!
						replays++
					}
					skipped++
					continue
				}
				return error('${file} run ${i}: ${err}')
			}
			actual := decode_json(raw)!
			expected := run['trace']!.as_array()
			trace := actual['trace']!.as_array()
			if trace.len != expected.len || actual['result']! != run['result']! {
				return error('${file} run ${i}: result mismatch')
			}
			for j, e in trace {
				if e != expected[j] {
					return error('${file} run ${i}, callback ${j}: ${e} != ${expected[j]}')
				}
			}
			runs++
			calls += trace.len
			result := run['result']!.as_map()
			if result['status']!.str() == 'fail' {
				verify_replay(run, result, file, i)!
				replays++
			}
		}
	}
	if runs == 0 { return error('no supported histories') }
	println('${runs} runs, ${calls} callbacks, ${replays} replays, ${skipped} skipped')
}

fn verify_replay(run Object, result Object, file string, i int) ! {
	mut replay := Object{}
	replay['program'] = run['program']!
	replay['op'] = 'replay'
	replay['blob'] = result['blob']!
	result_event := decode_json(execute(replay)!)!
	if result_event['event']! != run['trace']!.as_array().last() || result_event['blob']! != result['blob']! {
		return error('${file} run ${i}: replay mismatch')
	}
}
