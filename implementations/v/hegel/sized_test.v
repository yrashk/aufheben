module hegel

fn test_scalar_intervals_and_seed() ! {
	ascii := Sized{ minimum: 1, maximum: 1, limit: 127, high: 64, include: '09' }.prepare()!
	assert ascii.intervals == [[0, 64]]
	assert ascii.generate(Settings{ seed: 2148698493665118744, budget: 1 })! == [[u8(4)]]
	unicode := Sized{ maximum: 1 }.prepare()!
	assert unicode.intervals == [[0, 0xd7ff], [0xe000, 0x10ffff]]
	history := unicode.generate(Settings{ seed: 7083964852767277447, budget: 64 })!
	assert history[35] == '?'.bytes()
	if _ := Sized{ include: '0', exclude: '0' }.prepare() {
		assert false
	}
}

fn test_generated_sized_values() ! {
	specs := [
		Sized{ minimum: 1, maximum: 300, bytes_only: true },
		Sized{ minimum: 2, maximum: 64 },
		Sized{ minimum: 1, maximum: 1, low: 0xd7ff, high: 0xe002, exclude: rune(0xe000).str(), include: 'A' },
		Sized{ minimum: 1, maximum: 12, low: 1, high: 0, include: '🚀β0\x00' },
	]
	for spec in specs {
		g := spec.prepare()!
		for value in g.generate(Settings{ seed: 424242, budget: 128 })! {
			assert g.replay(g.blob(value)!)! == value
			if spec.bytes_only {
				assert value.len >= spec.minimum && value.len <= spec.maximum
			} else {
				rs := value.bytestr().runes()
				assert rs.len >= spec.minimum && rs.len <= spec.maximum
				for cp in rs {
					assert int(cp) < 0xd800 || int(cp) > 0xdfff
					assert int(cp) <= 0x10ffff
					assert (int(cp) >= spec.low && int(cp) <= spec.high) || cp in spec.include.runes()
					assert cp !in spec.exclude.runes()
				}
			}
		}
	}
}

fn test_one_scalar_tape_and_rejections() ! {
	g := Sized{ minimum: 1, maximum: 1, low: 1, high: 0, include: '🚀' }.prepare()!
	raw := [u8(1), 0, 0, 0, 4, 1, 0, 0, 0, 128, 246, 1, 0]
	assert payload(g.blob('🚀'.bytes())!)! == raw
	for suffix in [[u8(0), 216, 0, 0], [u8(65), 0, 0, 0], [u8(128), 246, 1], [u8(0), 0, 17, 0]] {
		mut invalid := raw[..9].clone()
		invalid << suffix
		bad := encode_envelope(invalid)!
		if _ := g.replay(bad) {
			assert false
		}
	}
}

fn test_empty_domain_vs_empty_draw() ! {
	empty := Sized{ low: 1, high: 0 }.prepare()!
	assert empty.generate(Settings{ budget: 8 })! == [[]u8{}]
	blank := empty.blob([]u8{})!
	assert payload(blank)! == []u8{len: 4}
	for binary_mode in [false, true] {
		fixed := Sized{ bytes_only: binary_mode }.prepare()!
		assert fixed.generate(Settings{ budget: 8 })!.len == 8
		if _ := fixed.replay(blank) {
			assert false
		}
		assert payload(fixed.blob([]u8{})!)!.len == 9
	}
}
