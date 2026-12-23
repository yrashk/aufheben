module hegel

import math

pub enum ShapeKind {
	integer
	boolean
	constant
	sample
	affine
	tuple
	branch
	sequence
	unique
	set
	tree
}

pub type Atom = bool | i64 | string | u64

pub struct Shape {
pub:
	kind    ShapeKind
	unsigned ?Unsigned
	probability f64 = 0.5
	low     i64
	high    i64
	scale   i64 = 1
	offset  i64
	values  []Atom
	parts   []Shape
	minimum int
	maximum int
	depth   int
	leaves  int
}

pub struct Value {
pub:
	kind  ShapeKind
	atom  Atom = i64(0)
	items []Value
}

pub struct CompositionTrial {
pub:
	draw        Value
	choices     []Choice
	interrupted bool
}

pub struct CompositionReport {
pub:
	trace  []CompositionTrial
	status Status
}

struct Span {
	start int
mut:
	end int
}

struct CompositeCase {
	minimal bool
	prefix  []Choice
mut:
	child   Stream
	nodes   []Choice
	labels  []string
	groups  map[string][]Span
	stopped bool
}

// Structural labels intentionally ignore scalar bounds. A candidate
// copy still checks the first choice's constraints before taking a donor.
fn (g Shape) label() string {
	if g.parts.len == 0 { return g.kind.str() }
	return g.kind.str() + '(' + g.parts.map(it.label()).join(',') + ')'
}

fn (g Shape) validate_shape(depth int) ! {
	if depth > 100 || g.low > g.high || g.minimum < 0 || g.maximum < g.minimum || g.maximum > 1024 {
		return error('invalid shape')
	}
	if bounds := g.unsigned {
		if g.kind != .integer || bounds.low > bounds.high {
			return error('invalid unsigned interval')
		}
	}
	if g.kind == .boolean && (math.is_nan(g.probability) || g.probability < 0 || g.probability > 1) {
		return error('invalid Boolean probability')
	}
	if g.kind == .tree && (g.depth < 0 || g.depth > 100 || g.leaves < 1 || g.leaves > 4096) {
		return error('invalid recursion limits')
	}
	if g.kind in [.sequence, .unique, .set] && g.parts.len != 1 { return error('missing element') }
	if g.kind in [.unique, .set] && (g.parts[0].kind != .integer || g.parts[0].unsigned != none) {
		return error('expected integer element')
	}
	if g.kind == .branch && g.parts.len == 0 { return error('empty branch') }
	if g.kind in [.constant, .sample] && g.values.len == 0 { return error('empty population') }
	if g.kind == .affine {
		Integers{ low: g.low, high: g.high, scale: g.scale, offset: g.offset }.validate()!
	}
	for part in g.parts { part.validate_shape(depth + 1)! }
}

fn (mut c CompositeCase) open_span(key string) int {
	if key !in c.groups { c.labels << key }
	i := c.groups[key].len
	c.groups[key] << Span{ start: c.nodes.len }
	return i
}

fn (mut c CompositeCase) integer(lo i64, hi i64) i64 {
	slot := c.open_span('int')
	center := math.max(lo, math.min(i64(0), hi))
	mut x := center
	if c.nodes.len < c.prefix.len {
		n := c.prefix[c.nodes.len]
		if center < hi { x++ } else if center > lo { x-- }
		if wide := n.unsigned {
			if hi >= 0 && wide.value >= u64(center) && wide.value <= u64(hi) {
				x = i64(wide.value)
			}
		} else if !n.flag && n.value >= lo && n.value <= hi {
			x = n.value
		}
	} else if !c.minimal {
		x = c.child.integer(lo, hi)
	}
	c.nodes << Choice{ low: lo, high: hi, value: x }
	c.groups['int'][slot].end = c.nodes.len
	return x
}

fn (mut c CompositeCase) unsigned_integer(g Unsigned) u64 {
	slot := c.open_span('int')
	mut x := g.low
	if c.nodes.len < c.prefix.len {
		n := c.prefix[c.nodes.len]
		if g.low < g.high { x++ }
		if u := n.unsigned {
			if u.value >= g.low && u.value <= g.high { x = u.value }
		} else if !n.flag && n.value >= 0 && u64(n.value) >= g.low && u64(n.value) <= g.high {
			x = u64(n.value)
		}
	} else if !c.minimal {
		x = c.child.unsigned(g.low, g.high)
	}
	c.nodes << Choice{ unsigned: UnsignedChoice{ low: g.low, high: g.high, value: x } }
	c.groups['int'][slot].end = c.nodes.len
	return x
}

fn (mut c CompositeCase) flag(p f64, forced bool, value bool, marker bool) bool {
	mut yes := value
	if !forced {
		if c.nodes.len < c.prefix.len {
			n := c.prefix[c.nodes.len]
			yes = !n.flag || n.value != 0
		} else if !c.minimal {
			yes = if marker {
				(c.child.word() & 255) >= u64(math.clamp(256 * (1 - p), 1, 255))
			} else {
				c.child.coin(p)
			}
		}
	}
	c.nodes << Choice{ flag: true, p: p, forced: forced, value: i64(yes) }
	return yes
}

fn (mut c CompositeCase) draw(g Shape) Value {
	label := g.label()
	slot := c.open_span(label)
	defer { c.groups[label][slot].end = c.nodes.len }
	match g.kind {
		.tree { return c.tree(g) }
		.integer {
			if bounds := g.unsigned {
				return Value{ atom: c.unsigned_integer(bounds) }
			}
			return Value{ atom: c.integer(g.low, g.high) }
		}
		.boolean {
			b := c.open_span('bool')
			p := g.probability
			x := c.flag(p, p == 0 || p == 1, p == 1, false)
			c.groups['bool'][b].end = c.nodes.len
			return Value{ kind: .boolean, atom: x }
		}
		.constant { return Value{ kind: .constant, atom: g.values[0] } }
		.sample {
			index := c.integer(0, g.values.len - 1)
			return Value{ kind: .sample, atom: g.values[int(index)] }
		}
		.affine {
			x := c.draw(Shape{ low: g.low, high: g.high })
			return Value{ kind: .affine, atom: g.scale * (x.atom as i64) + g.offset }
		}
		.branch {
			index := c.integer(0, g.parts.len - 1)
			return c.draw(g.parts[int(index)])
		}
		.tuple {
			mut items := []Value{}
			for part in g.parts {
				items << c.draw(part)
				if c.stopped { break }
			}
			return Value{ kind: .tuple, items: items }
		}
		.sequence, .set, .unique {
			mut items := []Value{}
			mut seen := map[i64]bool{}
			mut rejects := 0
			p := Series{ minimum: g.minimum, maximum: g.maximum }.continuation_probability()
			for {
				n := items.len
				stop := rejects > math.max(3, 2 * n)
				if stop && n < g.minimum {
					c.stopped = true
					break
				}
				if g.minimum == g.maximum {
					if n >= g.maximum { break }
				} else if !c.flag(p, stop || n < g.minimum || n >= g.maximum, n < g.minimum, true) {
					break
				}
				item := c.draw(g.parts[0])
				if c.stopped { break }
				if g.kind != .sequence {
					x := item.atom as i64
					if x in seen {
						rejects++
						continue
					}
					seen[x] = true
				}
				items << item
			}
			return Value{ kind: g.kind, items: items }
		}
	}
}

fn (c CompositeCase) candidates() [][]Span {
	mut result := [][]Span{}
	for key in c.labels {
		mut spans := c.groups[key].clone()
		spans.sort_with_compare(fn (a &Span, b &Span) int {
			if a.start != b.start { return a.start - b.start }
			return a.end - b.end
		})
		mut distinct := []Span{}
		for span in spans {
			if distinct.len == 0 || span != distinct.last() { distinct << span }
		}
		if distinct.len > 1 { result << distinct }
	}
	return result
}

fn (c CompositeCase) copy_span(groups [][]Span, mut rng Stream) []Choice {
	group := groups[rng.index(groups.len)]
	i := rng.index(group.len)
	j := rng.index(group.len - 1)
	k := j + int(j >= i)
	a, b := group[math.min(i, k)], group[math.max(i, k)]
	if a.start == a.end || b.start == b.end { return []Choice{} }
	x, y := c.nodes[a.start], c.nodes[b.start]
	if a_bounds := x.unsigned {
		b_bounds := y.unsigned or { return []Choice{} }
		if a_bounds.low != b_bounds.low || a_bounds.high != b_bounds.high { return []Choice{} }
	} else if y.unsigned != none {
		return []Choice{}
	}
	if x.flag != y.flag || x.low != y.low || x.high != y.high || x.p != y.p { return []Choice{} }
	if b.end <= a.end {
		mut prefix := c.nodes[..b.start].clone()
		prefix << c.nodes[a.start..]
		return prefix
	}
	src := if rng.word() >> 63 == 1 { a } else { b }
	mut prefix := c.nodes[..a.start].clone()
	prefix << c.nodes[src.start..src.end]
	prefix << c.nodes[a.end..b.start]
	prefix << c.nodes[src.start..src.end]
	prefix << c.nodes[b.end..]
	return prefix
}

fn choice_key(nodes []Choice) string {
	mut keys := []string{cap: nodes.len}
	for n in nodes {
		if u := n.unsigned {
			keys << u.value.str()
		} else if n.flag {
			keys << if n.value == 0 { 'f' } else { 't' }
		} else {
			keys << n.value.str()
		}
	}
	return keys.join(',')
}

pub fn (g Shape) generate(s Settings) !CompositionReport {
	g.validate_shape(0)!
	if s.budget < 1 { return error('invalid budget') }
	mut rng := root(s.seed)
	mut trace := []CompositionTrial{}
	mut seen := map[string]bool{}
	mut source := CompositeCase{}
	mut groups := [][]Span{}
	mut left, mut valid, mut bad := 0, 0, 0
	for valid < s.budget {
		mut prefix := []Choice{}
		for left > 0 {
			left--
			next := source.copy_span(groups, mut rng)
			if next.len > 0 && choice_key(next) !in seen {
				prefix = next.clone()
				break
			}
		}
		minimal := trace.len == 0 && s.budget > 1
		mut c := CompositeCase{
			prefix:  prefix
			minimal: minimal
			child:   if minimal {
				Stream{}
			} else {
				rng.spawn_case()
			}
		}
		draw := c.draw(g)
		trace << CompositionTrial{ draw: draw, choices: c.nodes, interrupted: c.stopped }
		seen[choice_key(c.nodes)] = true
		if c.stopped {
			bad++
			if valid < 10 && bad >= 50 && !s.suppress_filter {
				return CompositionReport{ trace: trace, status: .health_check }
			}
			if bad > 458 + 100 * valid { break }
		} else {
			valid++
			if prefix.len == 0 && valid >= 10 {
				source = c
				groups = c.candidates()
				if groups.len > 0 { left = 5 }
			}
		}
		if c.nodes.len == 0 { break }
	}
	return CompositionReport{
		trace:  trace
		status: if valid == 0 {
			Status.unsatisfiable
		} else {
			Status.pass
		}
	}
}
