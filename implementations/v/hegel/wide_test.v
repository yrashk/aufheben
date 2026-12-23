module hegel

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
