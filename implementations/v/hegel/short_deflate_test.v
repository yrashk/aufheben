module hegel

import compress.zlib
import math.big

fn test_short_deflate_round_trip() ! {
	for size in 0 .. 301 {
		for period in [1, 2, 3, 4, 7, 13, 16, 32, 49, 64, 128, 129, 143, 193, 257] {
			data := []u8{len: size, init: u8((index % period) * 131 + 254)}
			block := short_deflate(data) or { return error('unexpected fallback') }
			assert zlib.decompress(block)! == data
		}
	}
	for size in [301, 408, 409, 536, 537, 792, 793, 1023, 1024, 1025, 4096, 8192] {
		for period in [257, 384, 385, 512, 513, 768, 769, 999, 1025, 1537, 2049, 3073, 4097, 6145, 8171] {
			mut data := []u8{len: size}
			for i in 0 .. size {
				if i % period < 14 {
					data[i] = u8(i % period + 1)
				}
			}
			block := short_deflate(data) or { return error('unexpected fallback') }
			assert zlib.decompress(block)! == data
		}
	}
	if _ := short_deflate([]u8{len: 8193}) {
		assert false
	}
}

fn test_v1_wide_integer_envelopes() ! {
	// Exact hegeltest 0.6.1 envelopes for 27, 48 and 75-byte payloads.
	// At 48 bytes the encoder changes from fixed to dynamic codes.
	for i, width in [128, 296, 511] {
		x := big.one_int.left_shift(u32(width)) + big.integer_from_int([416, 0, 2][i])
		g := WideIntegers{ low: x, high: x }
		expected := ['AXicY2QAAi5BILGAkQEFMAIADSgAvw==', 'AXicjcAxAQAAAAFBvwqif0QiODSOThQISwAz',
			'AXicpcQxAQAACALB19FWNiM6dOCGG+I+LRVhFlkAzw=='][i]
		assert g.blob(x)! == expected
		assert g.inspect(expected)! == x
	}
}

fn test_long_distance_recording() ! {
	// Repeating A..K after 4050 bytes requires the last distance slot in a 4 KiB block.
	prefix := big.integer_from_string('91020243411355680035258945')!
	x := prefix + prefix.left_shift(32400) + big.one_int.left_shift(32680)
	g := WideIntegers{ low: x, high: x }
	saved := 'AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW'
	assert g.blob(x)! == saved
	assert g.inspect(saved)! == x
}

fn test_v1_list_envelope() ! {
	more := Choice{ flag: true, value: 1 }
	value := Choice{ value: 2 }
	nodes := [more, value, more, value, Choice{ flag: true }]
	assert encode(nodes)! == 'AXicY2VgYGBkZOBiBNJMCAYDAAH9ACU='
}

// F258. A 31-item recording requires a seven-bit header limit.
fn test_header_limit() ! {
	saved := 'AXicNc4/CoJwFMBxbQnsANEQDY0tXSGi2a2lucGpI9QFwhsoTjo4eAVRjyAeQBydVBTUH/7g+/MN78OD9++kyTB0mWLN2EjqAYs9hjoOH9p+lHmHzx7FFz3Vblfo7xhTW4MrOhamLf4FPg5YbtESjJeU7whfLprq2mXC9bvExGzG8Y7HM96aBcLiIkw='
	choices := decode(saved)!
	assert choices.len == 31
	assert encode(choices)! == saved
}
