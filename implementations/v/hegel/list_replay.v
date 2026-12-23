module hegel

pub type ListProperty = fn ([]i64) Verdict

fn (mut r TapeReader) integer(low i64, high i64) !Choice {
	item := r.next()!
	if item.flag || item.value < low || item.value > high {
		return error('incompatible integer choice')
	}
	return Choice{ low: low, high: high, value: item.value }
}

// A variable list consumes one marker before every element and a final
// stop, including forced markers at either bound. A fixed list consumes
// exactly its integers. A changed predicate can return a passing event.
pub fn (g Series) inspect_list(blob string, property ListProperty) !Event {
	if g.kind != .list || g.minimum < 0 || g.minimum > g.maximum || g.maximum > 1024 || g.low > g.high {
		return error('invalid list bounds')
	}
	mut r := reader(payload(blob)!)!
	mut nodes := []Choice{}
	mut xs := []i64{}
	p := g.continuation_probability()
	for i in 0 .. g.maximum + 1 {
		if g.minimum != g.maximum {
			forced := i < g.minimum || i == g.maximum
			mut more := i < g.maximum
			if forced {
				// A forced slot only occupies a position. Skip its entire
				// record, even if the supplied tag is a nested stream.
				if r.left > 0 {
					r.pos = record_end(r.data, r.pos, 0)!
					r.left--
				}
			} else {
				marker := r.next()!
				if !marker.flag { return error('incompatible continuation') }
				more = marker.value != 0
			}
			nodes << Choice{ flag: true, value: i64(more), p: p, forced: forced }
			if !more { break }
		} else if i == g.maximum {
			break
		}
		item := r.integer(g.low, g.high)!
		nodes << item
		xs << item.value
	}
	r.finish()!
	return Event{ phase: .final, draws: xs, nodes: nodes, verdict: property(xs) }
}

pub fn (g Series) replay_list(blob string, property ListProperty) !Event {
	e := g.inspect_list(blob, property)!
	if e.verdict != .fail { return error('did not reproduce') }
	return e
}

// A counted sequence has no continuation markers. Its count and each
// element are separate draws, with optional count-dependent bounds.
pub struct Counted {
pub:
	low   i64
	high  i64
	sized bool
}

pub fn (g Counted) inspect(blob string, property ListProperty) !Event {
	if g.low < 0 || g.high < g.low { return error('invalid count bounds') }
	mut r := reader(payload(blob)!)!
	count := r.integer(g.low, g.high)!
	if count.value > 1024 { return error('count too large') }
	lo := if g.sized { i64(0) } else { g.low }
	hi := if g.sized && count.value > 0 { g.high / count.value } else { g.high }
	mut nodes := [count]
	mut xs := [count.value]
	for _ in 0 .. int(count.value) {
		item := r.integer(lo, hi)!
		nodes << item
		xs << item.value
	}
	r.finish()!
	return Event{ phase: .final, draws: xs, nodes: nodes, verdict: property(xs) }
}

pub fn (g Counted) replay(blob string, property ListProperty) !Event {
	e := g.inspect(blob, property)!
	if e.verdict != .fail { return error('did not reproduce') }
	return e
}
