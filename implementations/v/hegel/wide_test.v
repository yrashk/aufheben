module hegel

import encoding.binary
import math.big

fn test_large_domains() ! {
	one := big.one_int
	for width in [63, 64, 126, 127, 128, 256, 512, 1024] {
		top := one.left_shift(u32(width))
		for g in [WideIntegers{ low: top - one, high: top }, WideIntegers{ low: top.neg(), high: top },
			WideIntegers{ low: top.neg(), high: top.neg() + big.integer_from_int(256) }] {
			for seed in 0 .. 8 {
				xs := g.generate(Settings{ seed: u64(seed), budget: 16 })!
				assert xs.len == 16
				assert xs[0] == clipped(big.zero_int, g.low, g.high)
				for x in xs {
					assert x >= g.low && x <= g.high
				}
			}
		}
	}
}

fn test_uniform_wide_uses_both_limbs() {
	mut r := root(42)
	mut check := root(42)
	lo := big.integer_from_u64(check.word())
	hi := big.integer_from_u64(check.word())
	assert r.uniform128(big.one_int.left_shift(128)) == hi.left_shift(64) + lo
}

fn test_wide_unsigned_agreement() ! {
	for low in [u64(0), u64(1) << 63, max_u64 - 256] {
		narrow := Unsigned{ low: low, high: max_u64 }
		wide := WideIntegers{ low: big.integer_from_u64(low), high: big.integer_from_u64(max_u64) }
		for seed in 0 .. 12 {
			s := Settings{ seed: u64(seed), budget: 32 }
			values := narrow.generate(s, false)!
			for i, x in wide.generate(s)! {
				assert big.integer_from_u64(values[i][0].value) == x
			}
		}
	}
}

fn test_wide_replay_and_changed_predicate() ! {
	for width in [7, 8, 63, 64, 127, 128, 1024] {
		pivot := big.one_int.left_shift(u32(width))
		g := WideIntegers{ low: pivot.neg() - big.one_int, high: pivot }
		for x in [g.low, pivot.neg(), pivot - big.one_int, pivot] {
			blob := g.blob(x)!
			assert g.replay(blob, fn [x] (value big.Integer) bool { return value == x })! == x
			if _ := g.replay(blob, fn [x] (value big.Integer) bool { return value != x }) {
				assert false
			}
			smaller := WideIntegers{ low: x + big.one_int, high: x + big.one_int }
			if _ := smaller.inspect(blob) {
				assert false
			}
		}
	}
}

fn test_unsigned_composition_tape_preserves_high_bit() ! {
	g := Shape{ unsigned: Unsigned{ low: max_u64, high: max_u64 } }
	row := g.generate(Settings{ seed: 42, budget: 1 })!.trace[0]
	domain := WideIntegers{ low: big.zero_int, high: big.integer_from_u64(max_u64) }
	assert domain.inspect(encode(row.choices)!)! == domain.high
}

fn test_wide_dependent_translation() ! {
	span := big.one_int.left_shift(128) + big.one_int
	settings := Settings{ seed: 1471013, budget: 31 }
	for negative in [false, true] {
		mut offsets := [][]big.Integer{}
		for bits in [129, 2048] {
			anchor := big.one_int.left_shift(u32(bits))
			low := if negative { anchor.neg() - span } else { anchor }
			g := WideIntegers{ low: low, high: low + span }
			scalars := g.generate(settings)!
			rows := g.dependent(settings)!
			assert rows.len == settings.budget
			for i, row in rows {
				assert row.len == 3
				if i < 10 { assert row[0].value == scalars[i] }
				a, b, c := row[0].value, row[1].value, row[2]
				assert c.low == if a < b { a } else { b }
				assert c.high == if a > b { a } else { b }
				assert c.low <= c.value && c.value <= c.high
				current := [scalars[i] - low, a - low, b - low, c.value - low]
				if bits == 129 {
					offsets << current
				} else {
					assert offsets[i] == current
				}
			}
		}
	}
}

fn test_wide_integer_record_lengths_and_sign_extension() ! {
	for bits in [1153, 2039, 2047, 4095] {
		pivot := big.one_int.left_shift(u32(bits))
		g := WideIntegers{ low: pivot.neg() - big.one_int, high: pivot }
		for x in [g.low, pivot.neg(), pivot] {
			blob := g.blob(x)!
			assert g.replay(blob, fn [x] (n big.Integer) bool { return n == x })! == x
			mut raw := payload(blob)!
			n := if x == pivot.neg() { bits / 8 + 1 } else { (bits + 1) / 8 + 1 }
			assert raw.len == n + 10
			assert binary.little_endian_u32(raw[6..]) == u32(n)
			pad := if x < big.zero_int { u8(255) } else { u8(0) }
			binary.little_endian_put_u32_at(mut raw, u32(n + 2), 6)
			raw << pad
			if _ := g.inspect(encode_envelope(raw)!) { assert false }
			raw << pad
			val := g.inspect(encode_envelope(raw)!)!
			assert val == x
			assert g.blob(val)! == blob
		}
	}
}
