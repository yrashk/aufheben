module hegel

import math
import math.bits

fn test_float_replay_raw_bits_and_domain_changes() ! {
	for width in [32, 64] {
		d := Floats{ width: width }.domain()!
		for pattern in [u64(0), negative_zero, 0x7ff0000000000123, 0xfff8000000000123,
			0x7ff0000000000000, 0xfff0000000000000, bits.f64_bits(d.tiny), bits.f64_bits(-d.normal),
			bits.f64_bits(max_double)] {
			x := bits.f64_from_bits(pattern)
			blob := d.blob(x)!
			t, saved := d.replay(blob)!
			assert bits.f64_bits(t.raw) == pattern
			assert blob == saved
			if math.is_nan(x) || math.is_inf(x, 0) || x == 0 {
				assert bits.f64_bits(t.value) == pattern
			}
			excluded := if pattern & negative_zero != 0 {
				Floats{ width: width, low: 0 }.domain()!
			} else {
				Floats{ width: width, high: bits.f64_from_bits(negative_zero) }.domain()!
			}
			if _, _ := excluded.replay(blob) {
				assert false
			}
		}
	}
}

fn test_float_generation_and_replay_agree() ! {
	for width in [32, 64] {
		d := Floats{ width: width }.domain()!
		for seed in 0 .. 8 {
			for t in d.generate(Settings{ seed: u64(seed), budget: 64 })! {
				assert d.valid(t.raw)
				replayed, _ := d.replay(d.blob(t.raw)!)!
				assert bits.f64_bits(t.value) == bits.f64_bits(replayed.value)
				if width == 32 && math.abs(t.raw) <= max_double {
					assert math.abs(t.value) <= max_single
				}
			}
		}
	}
}

fn test_float_adjacent_signed_zero_and_magnitude() ! {
	nz := bits.f64_from_bits(negative_zero)
	if _ := (Floats{ low: 0, high: nz }).domain() {
		assert false
	}
	d := Floats{ low: nz, high: nz }.domain()!
	assert bits.f64_bits(d.simplest()) == negative_zero
	assert !d.valid(0)
	narrow := Floats{ width: 32 }.domain()!
	assert narrow.valid(narrow.tiny)
	assert !narrow.valid(narrow.tiny / 2)
	assert narrow.project(1.0 + math.ldexp(1, -24)) == 1
	assert narrow.project(1.0 + math.ldexp(1, -23)) > 1
}
