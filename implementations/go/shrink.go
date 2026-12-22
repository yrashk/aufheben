package hegel

import (
	"cmp"
	"fmt"
	"math"
	"math/big"
	"math/bits"
	"slices"
)

// The portable shrinker records every observed pass over integer and
// nonnegative list-sum predicates. Candidates are immutable once submitted.
type reducer struct {
	improvements                        int // successful adoptions, not callback count
	clone                               *cloneScalar
	p                                   object
	trace                               []object
	r                                   *stream
	lists, reflected, fixedPair, coarse bool
	lo, hi                              int64
	origin                              *big.Int
	minimum, limit                      int
	partials                            [][]any
	q                                   float64
	best, checkpoint                    []int64
	changed                             map[int]bool
	seen                                map[string][]int64
}
type mode int

const (
	reduce mode = iota
	inspect
	probe
	continuation
)

func search(try func(int64) bool) {
	k := int64(1)
	for try(k) {
		if k < 5 {
			k++
		} else if k <= math.MaxInt64/2 {
			k *= 2
		} else {
			return
		}
	}
	if k > 5 {
		for a := k / 2; k-a > 1; {
			m := a + (k-a)/2
			if try(m) {
				a = m
			} else {
				k = m
			}
		}
	}
}
func minimize(current func() int64, try, prefix func(int64) bool) {
	try(0)
	try(1)
	initial := current()
	size := int64(bits.Len64(uint64(initial)))
	search(func(k int64) bool { return k < size && try(initial%(1<<(size-k))) })
	if base := current(); base > 255 {
		try(base >> (bits.Len64(uint64(base)) - 8))
		try(base & 255)
	}
	for current() > 0 {
		before := current()
		search(func(k int64) bool { return try(before >> k) })
		for _, d := range []int64{3, 5, 7, 10} {
			if current() >= d {
				try(current() / d)
			}
		}
		n := current()
		for d := int64(2); d <= 1000 && d*d <= n; d++ {
			if n%d == 0 {
				if d > 7 {
					try(current() / d)
				}
				for n%d == 0 {
					n /= d
				}
			}
		}
		if n > 7 {
			try(current() / n)
		}
		for _, radix := range []int64{10, 2} {
			n := current()
			for power := radix; power < n && n%power == 0; power *= radix {
				if (n/power)%radix != 0 {
					try(power)
					break
				}
			}
		}
		for _, step := range []int64{2, 1} {
			base := current()
			search(func(k int64) bool { return k <= base/step && try(base-k*step) })
		}
		if before == current() {
			break
		}
	}
	distance := current()
	width := bits.Len64(uint64(distance))
	for keep, step := 2, 1; distance > 255 && keep < width; keep += step {
		if prefix(distance >> (width - keep)) {
			break
		}
		if keep >= 8 && keep&(keep-1) == 0 {
			step = keep / 2
		}
	}
}
func rank(x int64) uint64 {
	if x > 0 {
		return 2*uint64(x) - 1
	}
	return 2 * uint64(-x)
}
func better(xs, ys []int64) bool {
	if len(xs) != len(ys) {
		return len(xs) < len(ys)
	}
	return slices.CompareFunc(xs, ys, func(x, y int64) int { return cmp.Compare(rank(x), rank(y)) }) < 0
}

// Keep the absolute choice arbitrary precision. Only the signed distance
// from the nearest in-range value to zero enters the scalar search.
func (s *reducer) distance(x *big.Int) int64 {
	d := new(big.Int).Sub(x, s.origin)
	if s.reflected {
		d.Neg(d)
	}
	if !d.IsInt64() || d.Int64() == math.MinInt64 {
		panic("unsupported search distance")
	}
	return d.Int64()
}
func (s *reducer) restore(x int64) any {
	if s.lists {
		return x
	}
	v := big.NewInt(x)
	if s.reflected {
		v.Neg(v)
	}
	v.Add(v, s.origin)
	if v.IsInt64() {
		return v.Int64()
	}
	return v
}
func (s *reducer) nodes(xs []int64) []node {
	if !s.lists {
		return []node{{"integer", s.restore(xs[0]), false, object{"min_value": s.p["lo"], "max_value": s.p["hi"], "weights": nil, "shrink_towards": int64(0)}}}
	}
	if s.fixedPair {
		ns := make([]node, len(xs))
		for i, x := range xs {
			ns[i] = intNode(s.lo, s.hi, x)
		}
		return ns
	}
	ns := make([]node, 0, 2*len(xs)+1)
	for i, x := range xs {
		ns = append(ns, boolNode(s.q, true, i < s.minimum), intNode(s.lo, s.hi, x))
	}
	return append(ns, boolNode(s.q, false, len(xs) == s.limit))
}
func (s *reducer) tape(xs []int64) []any {
	ts := []any{}
	for _, x := range xs {
		if s.lists && !s.fixedPair {
			ts = append(ts, true)
		}
		ts = append(ts, s.restore(x))
	}
	if s.lists && !s.fixedPair {
		ts = append(ts, false)
	}
	return ts
}
func (s *reducer) event(xs []int64, phase string) object {
	draws := make([]any, len(xs))
	for i, x := range xs {
		draws[i] = s.restore(x)
	}
	if s.lists {
		draws = []any{draws}
	} else if s.p["kind"] == "affine" {
		draws[0] = s.p["offset"].(int64) + s.p["scale"].(int64)*s.restore(xs[0]).(int64)
	}
	var ns []node
	if phase != "unreported" {
		ns = s.nodes(xs)
	}
	return object{"phase": phase, "draws": draws, "verdict": verdict(s.p, draws), "choice_nodes": ns}
}
func (s *reducer) attempt(xs []int64, m mode) bool {
	if s.improvements >= 500 {
		return false
	}
	if len(xs) < s.minimum || s.fixedPair && len(xs) != 2 {
		return false
	}
	lower := better(xs, s.best)
	if !lower && m == reduce {
		return false
	}
	var e object
	if s.clone != nil && s.clone.pair {
		if len(xs) != 2 || xs[0] < s.lo || xs[0] > s.hi || xs[1] < s.lo || xs[1] > s.clone.second {
			return false
		}
		key := fmt.Sprint(xs)
		e = s.clone.cache[key]
		if e == nil || m == continuation {
			e = s.clone.evaluate(newCase(nil, nestedTape(s.clone.depth, s.tape(xs))), "shrink")
			s.clone.cache[key] = e
		}
	} else if s.clone != nil {
		e = s.clone.trial(s.restore(xs[0]))
	} else {
		e = s.event(xs, "shrink")
	}
	ok := lower && m != inspect && e["verdict"] == "fail"
	key := fmt.Sprint(xs)
	if _, known := s.seen[key]; !known || m == continuation {
		if m == probe {
			s.r.spawn()
		}
		s.seen[key] = xs
		e["accepted"] = ok && !(s.coarse && xs[0] == 0)
		s.trace = append(s.trace, e)
	}
	if ok {
		s.improvements++
		s.best = xs
		if len(xs) != len(s.checkpoint) {
			clear(s.changed)
		} else {
			for i, x := range xs {
				if x != s.checkpoint[i] {
					s.changed[i] = true
				}
			}
		}
	}
	return ok
}
func (s *reducer) replace(i int, x int64, m mode) bool {
	if s.best[i] == x {
		return true
	}
	if x < s.lo || x > s.choiceLimit(i) {
		return false
	}
	xs := slices.Clone(s.best)
	xs[i] = x
	return s.attempt(xs, m)
}
func (s *reducer) byIndex(i int, d int64, m mode) {
	s.neighbor(i, s.best[i], d, m)
}
func (s *reducer) neighbor(i int, anchor, d int64, m mode) {
	paired := min(uint64(-s.lo), uint64(s.hi))
	distance := uint64(max(anchor, -anchor))
	j := distance + paired
	if distance <= paired {
		j = rank(anchor)
	}
	if d < 0 && j < uint64(-d) || d > 0 && j > math.MaxUint64-uint64(d) {
		return
	}
	j += uint64(d)
	if j > uint64(s.choiceLimit(i))-uint64(s.lo) {
		return
	}
	var x int64
	if j <= 2*paired {
		if j%2 != 0 {
			x = int64(j/2) + 1
		} else {
			x = -int64(j / 2)
		}
	} else if s.lo == 0 || uint64(s.hi) > uint64(-s.lo) {
		x = int64(j - paired)
	} else {
		x = -int64(j - paired)
	}
	s.replace(i, x, m)
}
func (s *reducer) offset() {
	if s.clone != nil && s.clone.pair {
		s.pairOffset()
		return
	}
	active := []int{}
	base := s.best
	offset := int64(math.MaxInt64)
	for i, x := range base {
		if x > 0 && s.changed[i] {
			active = append(active, i)
			offset = min(offset, x)
		}
	}
	if len(active) > 1 {
		search(func(k int64) bool {
			if k > offset {
				return false
			}
			xs := slices.Clone(base)
			for _, i := range active {
				xs[i] -= k
			}
			return s.attempt(xs, reduce)
		})
		clear(s.changed)
		s.checkpoint = s.best
	}
}
func (s *reducer) binary() {
	for {
		old := s.best
		for i := range s.best {
			minimize(func() int64 { return max(s.best[i], -s.best[i]) }, func(x int64) bool {
				if s.replace(i, x, reduce) || (x > 0 && s.replace(i, -x, reduce)) {
					s.offset()
					return true
				}
				return false
			}, func(x int64) bool {
				if s.best[i] < 0 {
					x = -x
				}
				return s.replace(i, x, reduce)
			})
		}
		if slices.Equal(old, s.best) {
			return
		}
	}
}
func (s *reducer) group(places []int) {
	try := func(v int64) bool {
		if v < 0 {
			return false
		}
		xs := slices.Clone(s.best)
		for _, i := range places {
			xs[i] = v
		}
		return s.attempt(xs, reduce)
	}
	try(0)
	base := s.best[places[0]]
	search(func(k int64) bool { return try(base >> k) })
	for _, step := range []int64{2, 1} {
		search(func(k int64) bool { return try(s.best[places[0]] - k*step) })
	}
}
func (s *reducer) deleteSpans() {
	for {
		old := s.best
		previous := -1
		for k := 0; k < 2*len(s.best); k++ {
			i := k / 2
			xs := slices.Concat(s.best[:i], s.best[i+1:])
			if len(xs) >= s.minimum {
				s.attempt(xs, reduce)
			} else if previous != i {
				previous = i
				s.raw(s.tape(xs))
			}
		}
		if slices.Equal(old, s.best) {
			break
		}
	}
}
func (s *reducer) duplicates() {
	if len(s.best) <= 1 {
		return
	}
	s.attempt(nil, reduce)
	for {
		snapshot := s.best
		seen := map[int64]bool{}
		for _, value := range snapshot {
			if value == 0 || seen[value] {
				continue
			}
			seen[value] = true
			places := []int{}
			for i, v := range snapshot {
				if v == value {
					places = append(places, i)
				}
			}
			if len(places) < 2 {
				continue
			}
			s.group(places)
			if len(places) >= 3 && len(places) <= 8 {
				for j := range places {
					if slices.ContainsFunc(places, func(i int) bool { return s.best[i] != value }) {
						break
					}
					s.group(slices.Concat(places[:j], places[j+1:]))
				}
			}
		}
		if slices.Equal(snapshot, s.best) {
			break
		}
	}
}
func asNumber(x any) int64 {
	switch x {
	case true:
		return 1
	case false:
		return 0
	}
	return x.(int64)
}

// Removing an odd-length chunk can move integer values into flag slots.
// A prefix that ends before the stop flag can interrupt a draw.
func (s *reducer) raw(ts []any) {
	xs := []int64{}
	for i, x := range ts {
		if i%2 == 1 {
			xs = append(xs, asNumber(x))
		} else if len(xs) >= s.minimum && asNumber(x) == 0 {
			s.attempt(xs, reduce)
			return
		}
	}
	ns := s.nodes(xs)
	partial := ns[:len(ns)-1]
	if len(ts)%2 == 1 {
		partial = append(partial, boolNode(s.q, true, len(xs) < s.minimum))
	}
	for _, v := range s.seen {
		if len(v) >= len(xs) && slices.Equal(v[:len(xs)], xs) && (len(ts)%2 == 0 || len(v) > len(xs)) {
			return
		}
	}
	// Only a strictly longer path predicts an interrupted callback.
	path := s.tape(xs)[:len(ts)]
	if len(ts)%2 != 0 {
		path[len(path)-1] = true
	}
	known := false
	for _, prev := range s.partials {
		if len(prev) >= len(path) && slices.Equal(prev[:len(path)], path) {
			if len(prev) > len(path) {
				return
			}
			known = true
		}
	}
	if !known {
		s.partials = append(s.partials, path)
	}
	s.trace = append(s.trace, object{"phase": "shrink", "draws": []any{}, "verdict": "interrupted", "choice_nodes": partial, "accepted": false})
}

// Repeated windows propose deleting the choices between their starts.
// Group by value, then check that forced markers agree at both positions.
func (s *reducer) repeatCuts(ts []any) {
	type cut struct{ start, end int }
	seen := make(map[cut]bool)
	var cuts []cut
	forced := func(i int) bool { return i%2 == 0 && (i < 2*s.minimum || i == 2*s.limit) }
	for width := 4; width > 0; width-- {
		last := make(map[[4]any]int)
		for i := 0; i+width <= len(ts); i++ {
			var key [4]any
			copy(key[:], ts[i:i+width])
			j, ok := last[key]
			last[key] = i
			c := cut{j, i}
			if !ok || i-j < 2 || seen[c] {
				continue
			}
			same := true
			for k := range width {
				if forced(i+k) != forced(j+k) {
					same = false
					break
				}
			}
			if same {
				seen[c] = true
				cuts = append(cuts, c)
			}
		}
	}
	slices.SortFunc(cuts, func(a, b cut) int { return cmp.Or(cmp.Compare(b.start, a.start), cmp.Compare(b.end, a.end)) })
	for _, c := range cuts {
		live := s.tape(s.best)
		if c.end <= len(live) {
			s.raw(slices.Concat(live[:c.start], live[c.end:]))
		}
	}
}

func (s *reducer) chunks() {
	ts := s.tape(s.best)
	for k := 5; k > 0; k-- {
		for i := 0; i+k <= len(ts); i++ {
			s.raw(slices.Concat(ts[:i], ts[i+k:]))
		}
	}
	for k := min(8, len(ts)-1); k > 0; k-- {
		for i := len(ts) - k - 1; i >= 0; i-- {
			shorter := slices.Concat(ts[:i], ts[i+k:])
			s.raw(shorter)
			if i > 0 && asNumber(ts[i-1]) != 0 {
				if ts[i-1] == true {
					shorter[i-1] = false
				} else {
					shorter[i-1] = asNumber(ts[i-1]) - 1
				}
				s.raw(shorter)
			}
		}
	}
	s.repeatCuts(ts)
	ts = s.tape(s.best)
	for k := len(ts); k > 0; k /= 2 {
		for i := 0; i+k <= len(ts); {
			if asNumber(ts[i]) == 0 {
				i++
				continue
			}
			forced := i+k == len(ts) && len(s.best) == s.limit
			for j := range s.minimum {
				forced = forced || i <= 2*j && 2*j < i+k
			}
			if forced {
				i += k
				continue
			}
			xs := slices.Clone(ts)
			for j := i; j < i+k; j++ {
				if j%2 == 0 {
					xs[j] = false
				} else {
					xs[j] = int64(0)
				}
			}
			s.raw(xs)
			i += k
		}
	}
}
func (s *reducer) coordinated() {
	n := len(s.best)
	two := func(i int, x int64, j int, y int64) bool {
		xs := slices.Clone(s.best)
		xs[i], xs[j] = x, y
		return s.attempt(xs, reduce)
	}
	for {
		old := s.best
		for gap := 1; gap < min(8, n); gap++ {
			for i := n - gap - 1; i >= 0; i-- {
				j := i + gap
				a, b := s.best[i], s.best[j]
				if a <= s.hi-b && two(i, 0, j, b+a) {
					continue
				}
				left, right := int64(0), a
				for right-left > 1 {
					mid := left + (right-left)/2
					delta := a - mid
					if delta <= s.hi-b && two(i, mid, j, b+delta) {
						right = mid
					} else {
						left = mid
					}
				}
			}
		}
		if slices.Equal(old, s.best) {
			break
		}
	}
	for i := range n {
		for j := i + 1; j < min(i+4, n); j++ {
			x, y := s.best[i], s.best[j]
			search(func(k int64) bool { return k <= min(x, y) && two(i, x-k, j, y-k) })
		}
	}
	if n < s.limit && s.attempt(s.best[:n-1], reduce) {
		return
	}
	// Fixed pairs have adjacent integers. Variable lists interleave flags.
	gaps := 3
	if s.fixedPair {
		gaps = 1
	}
	for gap := 1; gap <= gaps; gap++ {
		for i := range n {
			if gap == 1 && s.attempt(s.best[:i], reduce) {
				return
			}
			a := s.best[i]
			if a == 0 {
				continue
			}
		targets:
			for _, v := range slices.Compact([]int64{0, a - 1}) {
				if gap == 2 || s.fixedPair {
					if i+1 >= n {
						continue
					}
					b := s.best[i+1]
					if s.fixedPair {
						s.replace(i, v, reduce)
					}
					for _, k := range []int64{1, 2, 4} {
						if k <= s.hi-b && two(i, v, i+1, b+k) {
							continue targets
						}
					}
					for k := int64(1); k <= min(128, s.hi); k *= 2 {
						two(i, v, i+1, k-1)
						two(i, v, i+1, k)
					}
					two(i, v, i+1, s.hi)
					continue
				}
				xs := slices.Clone(s.best)
				xs[i] = v
				if gap == 1 {
					s.attempt(xs, reduce)
				}
				size := i + (gap+1)/2
				if size < n && s.attempt(xs[:size], reduce) {
					return
				}
				if size == n && n < s.limit {
					prefix := s.tape(xs)
					prefix[len(prefix)-1] = true
					for range 3 {
						s.raw(prefix)
					}
				}
			}
		}
	}
}
func (s *reducer) redistribute() {
	remaining := s.hi
	for _, x := range s.best {
		if x > remaining {
			s.coordinated()
			return
		}
		remaining -= x
	}
	if len(s.best) > 1 {
		for {
			old := s.best
			for gap := 1; gap < min(8, len(s.best)); gap++ {
				for i := len(s.best) - gap - 1; i >= 0; i-- {
					j := i + gap
					xs := slices.Clone(s.best)
					xs[i], xs[j] = 0, xs[i]+xs[j]
					s.attempt(xs, reduce)
				}
			}
			if slices.Equal(old, s.best) {
				break
			}
		}
	}
	n := len(s.best)
	if s.fixedPair {
		return
	}
	if n > 1 && n < s.limit {
		s.attempt(s.best[:n-1], reduce)
	}
	for k := 1; k < n; k++ {
		s.attempt(s.best[:k], reduce)
	}
	for _, target := range slices.Compact([]int64{0, s.best[len(s.best)-1] - 1}) {
		if target < 0 {
			continue
		}
		lowered := slices.Clone(s.best)
		lowered[len(lowered)-1] = target
		s.attempt(lowered, reduce)
		if len(s.best) < s.limit {
			ts := s.tape(lowered)
			ts[len(ts)-1] = true
			for range 3 {
				s.raw(ts)
			}
		}
	}
}
func shrink(p object, trace []object, r *stream) ([]object, object) {
	s := reducer{p: p, r: r, trace: trace, lists: p["kind"] == "list", changed: map[int]bool{}}
	if s.lists {
		s.lo, s.hi = p["lo"].(int64), p["hi"].(int64)
		s.minimum = int(p["minimum"].(int64))
		s.limit = int(p["maximum"].(int64))
		s.fixedPair = s.limit == 2 && p["minimum"] == int64(2)
		s.q = probability(int(p["minimum"].(int64)), s.limit)
		for _, n := range trace[len(trace)-1]["choice_nodes"].([]node) {
			if n.Kind == "integer" {
				s.best = append(s.best, n.Value.(int64))
			}
		}
	} else {
		lo, hi := asBig(p["lo"]), asBig(p["hi"])
		s.origin = clampBig(new(big.Int), lo, hi)
		s.reflected = hi.Sign() < 0
		s.lo, s.hi = s.distance(lo), s.distance(hi)
		if s.reflected {
			s.lo, s.hi = s.hi, s.lo
		}
		x := asBig(trace[len(trace)-1]["choice_nodes"].([]node)[0].Value)
		s.best = []int64{s.distance(x)}
		s.coarse = lo.Sign() == 0 && s.best[0] <= 10
	}
	s.checkpoint = s.best
	s.seen = map[string][]int64{fmt.Sprint(s.best): s.best}
	for range 5 {
		s.trace = append(s.trace, s.event(s.best, "unreported"))
	}
	if s.lists {
		for i := range s.best {
			if s.best[i] <= 10 {
				s.replace(i, 0, inspect)
			}
		}
	}
	if s.fixedPair {
		s.attempt([]int64{0, 0}, reduce)
	}
	if !s.lists {
		s.scalar()
	}
	early, afterDelete, groupsFirst := false, false, false
	for s.lists {
		original := s.best
		if early {
			s.binary()
		}
		if s.lists {
			if s.fixedPair {
				s.duplicates()
			} else if groupsFirst {
				s.duplicates()
				s.deleteSpans()
				if len(s.best) < len(original) {
					groupsFirst = false
				}
			} else {
				s.deleteSpans()
				beforeGroups := s.best
				s.duplicates()
				groupsFirst = len(original) == len(s.best) && !slices.Equal(beforeGroups, s.best)
			}
		}
		if afterDelete {
			s.binary()
		}
		if s.minimum > 0 && !s.fixedPair {
			s.attempt(make([]int64, s.minimum), reduce)
		}
		for {
			before := s.best
			for i := range s.best {
				s.replace(i, 0, reduce)
				if s.best[i] < 0 {
					s.replace(i, -s.best[i], reduce)
				}
			}
			if s.fixedPair || slices.Equal(before, s.best) {
				break
			}
		}
		if s.lists && len(s.best) > 1 {
			xs := slices.Clone(s.best)
			slices.Sort(xs)
			s.attempt(xs, reduce)
			if s.fixedPair {
				for i := range s.best {
					s.replace(i, 0, reduce)
				}
				s.shortPair()
			} else {
				s.chunks()
			}
		}
		before := s.best
		if !early && !afterDelete {
			s.binary()
		}
		afterDelete = len(original) > len(s.best) && len(s.best) == s.minimum && s.minimum > 1 && !slices.Equal(before, s.best)
		early = len(original) == len(s.best) && len(s.best) > 1 && !slices.Equal(before, s.best)
		s.bisect()
		s.offset()
		if s.lists && len(s.best) > 0 {
			s.redistribute()
		}
		for i := range s.best {
			s.byIndex(i, 1, probe)
			x := s.lo
			if uint64(s.hi) > uint64(-x) {
				x = s.hi
			}
			s.replace(i, x, probe)
		}
		if s.lists && len(s.best) > 0 && len(s.best) < s.limit {
			child := r.spawn()
			xs := slices.Clone(s.best)
			for {
				xs = append(xs, child.integer(s.lo, s.hi))
				if len(xs) == s.limit || !child.coin(s.q) {
					s.attempt(xs, continuation)
					break
				}
				if len(xs) == len(s.best)+8 {
					prefix := s.nodes(xs)
					prefix[len(prefix)-1] = boolNode(s.q, true, false)
					s.trace = append(s.trace, object{"phase": "shrink", "draws": []any{}, "verdict": "interrupted", "choice_nodes": prefix, "accepted": false})
					break
				}
			}
		}
		for i := range s.best {
			for d := int64(1); d <= 5; d++ {
				s.byIndex(i, d, inspect)
				s.byIndex(i, -d, inspect)
			}
		}
		if slices.Equal(original, s.best) {
			break
		}
	}
	final := s.event(s.best, "final")
	encoded, err := blob(s.tape(s.best))
	if err != nil {
		panic(err)
	}
	return append(s.trace, final), object{"status": "fail", "draws": final["draws"], "blob": encoded}
}

// A fixed pair cannot end after one draw. Both deletion passes reach
// the callback unless a complete case has already covered that prefix.
func (s *reducer) shortPair() {
	if s.improvements >= 500 {
		return
	}
	for _, xs := range s.seen {
		if xs[0] == s.best[1] {
			return
		}
	}
	for range 2 {
		s.trace = append(s.trace, object{"phase": "shrink", "draws": []any{}, "verdict": "interrupted", "choice_nodes": s.nodes(s.best[1:]), "accepted": false})
	}
}

func (s *reducer) bisect() {
	for {
		old := s.best
		for i := range s.best {
			if s.reflected {
				break
			}
			a, b := int64(0), s.best[i]
			for b-a > 1 {
				m := a + (b-a)/2
				if s.replace(i, m, reduce) {
					b = m
				} else {
					a = m
				}
			}
		}
		if slices.Equal(old, s.best) {
			break
		}
	}
}

func (s *reducer) scalar() {
	// Bind deletion and individual minimization can bisect different values.
	passes := []func(){
		func() { s.replace(0, 0, reduce) },
		func() {
			if s.best[0] < 0 {
				s.replace(0, -s.best[0], reduce)
			}
		},
		s.binary, s.bisect, func() {
			s.bisect()
			if x := s.best[0]; x > 0 {
				s.replace(0, x-1, inspect)
			} else if x < 0 {
				s.replace(0, x+1, inspect)
			}
		},
		func() {
			s.byIndex(0, 1, probe)
			x := s.lo
			if uint64(s.hi) > uint64(-x) {
				x = s.hi
			}
			s.replace(0, x, probe)
		},
		func() {
			anchor := s.best[0]
			for d := int64(1); d <= 5; d++ {
				s.neighbor(0, anchor, d, probe)
				s.neighbor(0, anchor, -d, probe)
			}
		},
	}
	if s.clone != nil {
		passes = slices.Insert(passes, 1, func() { s.deleteClone(s.clone.depth) })
	}
	s.schedule(passes)
}
func (s *reducer) schedule(passes []func()) {
	for {
		var improved, idle []func()
		for _, pass := range passes {
			before := s.best
			pass()
			if !slices.Equal(before, s.best) {
				improved = append(improved, pass)
			} else {
				idle = append(idle, pass)
			}
		}
		if len(improved) == 0 {
			return
		}
		passes = append(improved, idle...)
	}
}
