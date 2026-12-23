module hegel

// Flip the high bit to reuse the signed scheduler's interval comparisons.
// Sampling and the public report always use the original unsigned bounds.
fn ordered(x u64) i64 {
	return i64(x ^ (u64(1) << 63))
}

fn unorder(x i64) u64 {
	return u64(x) ^ (u64(1) << 63)
}

pub struct Unsigned {
pub:
	low  u64
	high u64
}

pub struct UnsignedChoice {
pub:
	low   u64
	high  u64
	value u64
}

pub fn (g Unsigned) generate(s Settings, dependent bool) ![][]UnsignedChoice {
	series := Series{
		kind:    if dependent { Kind.dependent } else { Kind.list }
		low:     ordered(g.low)
		high:    ordered(g.high)
		minimum: 1
		maximum: 1
	}
	report := series.generate_series(s, true)!
	mut rows := [][]UnsignedChoice{}
	for e in report.trace {
		mut row := []UnsignedChoice{}
		for n in e.nodes {
			row << UnsignedChoice{ low: unorder(n.low), high: unorder(n.high), value: unorder(n.value) }
		}
		rows << row
	}
	return rows
}
