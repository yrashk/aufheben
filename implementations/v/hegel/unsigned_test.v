module hegel

fn test_unsigned_child_bounds() ! {
	sign := u64(1) << 63
	for g in [Unsigned{ low: 0, high: max_u64 }, Unsigned{ low: sign - 1, high: sign },
		Unsigned{ low: max_u64 - 256, high: max_u64 }, Unsigned{ low: max_u64, high: max_u64 }] {
		for seed in 0 .. 32 {
			rows := g.generate(Settings{ seed: u64(seed), budget: 32 }, true)!
			assert rows.len == 32
			for row in rows {
				assert row.len == 3
				for x in row {
					assert g.low <= x.low && x.low <= x.value
					assert x.value <= x.high && x.high <= g.high
				}
				a, b := row[0].value, row[1].value
				assert row[2].low == if a < b { a } else { b }
				assert row[2].high == if a < b { b } else { a }
			}
		}
	}
}

fn test_signed_unsigned_overlap() ! {
	for seed in 0 .. 16 {
		s := Settings{ seed: u64(seed), budget: 33 }
		g := Unsigned{ low: 0, high: u64(max_i64) }
		for dep in [false, true] {
			rows := g.generate(s, dep)!
			signed := Series{ kind: if dep { Kind.dependent } else { Kind.list }, high: max_i64, minimum: 1, maximum: 1 }
			other := signed.generate(s)!
			for i, row in rows {
				assert row.map(it.value) == other.trace[i].draws.map(u64(it))
			}
		}
	}
}
