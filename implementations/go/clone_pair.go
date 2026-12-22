package hegel

import (
	"fmt"
	"slices"
)

// Both coordinates use the same origin and direction. Unequal ceilings
// are supported for nonnegative choices starting at zero.
func pairLeaf(leaf *testCase, r *stream) *reducer {
	a, b := leaf.nodes[0], leaf.nodes[1]
	if a.Kind != "integer" || b.Kind != "integer" {
		return nil
	}
	lo, hi := asBig(a.Constraints["min_value"]), asBig(a.Constraints["max_value"])
	low, high := asBig(b.Constraints["min_value"]), asBig(b.Constraints["max_value"])
	if lo.Cmp(low) != 0 || (lo.Sign() != 0 && hi.Cmp(high) != 0) {
		return nil
	}
	s := scalarLeaf(a, leaf.depth, r)
	if s == nil {
		return nil
	}
	second := s.hi
	if lo.Sign() == 0 {
		if !high.IsInt64() {
			return nil
		}
		second = high.Int64()
	}
	// Leave headroom for sums, indexed neighbours and coordinated moves.
	if max(-s.lo, s.hi, second) > 1<<60 {
		return nil
	}
	s.clone.pair = true
	s.clone.second = second
	s.minimum = 2
	s.best = append(s.best, s.distance(asBig(b.Value)))
	s.checkpoint = s.best
	s.seen = map[string][]int64{fmt.Sprint(s.best): s.best}
	return s
}

func (s *reducer) choiceLimit(i int) int64 {
	if i == 1 && s.clone != nil && s.clone.pair {
		return s.clone.second
	}
	return s.hi
}

func absDistance(x int64) int64 { return max(x, -x) }
func direction(x int64) int64 {
	if x < 0 {
		return -1
	}
	return 1
}

// Alternate positive and negative distances until one side runs out.
func (s *reducer) position(x int64) int64 {
	paired := min(-s.lo, s.hi)
	if absDistance(x) <= paired {
		return int64(rank(x))
	}
	return absDistance(x) + paired
}
func (s *reducer) at(j int64) int64 {
	paired := min(-s.lo, s.hi)
	if j <= 2*paired {
		if j%2 == 1 {
			return (j + 1) / 2
		}
		return -(j / 2)
	}
	if s.lo == 0 || s.hi > -s.lo {
		return j - paired
	}
	return paired - j
}
func (s *reducer) pairTry(x, y int64) bool { return s.attempt([]int64{x, y}, reduce) }
func (s *reducer) pairOffset() {
	if len(s.changed) != 2 || s.best[0] == 0 || s.best[1] == 0 {
		return
	}
	a, b := s.best[0], s.best[1]
	limit := min(absDistance(a), absDistance(b))
	for _, sign := range []int64{1, -1} {
		if sign < 0 && s.lo >= 0 {
			break
		}
		search(func(k int64) bool {
			return k <= limit && s.pairTry(sign*(a-direction(a)*k), sign*(b-direction(b)*k))
		})
	}
	clear(s.changed)
	s.checkpoint = s.best
}
func (s *reducer) pairDuplicates() {
	for s.best[0] == s.best[1] && s.best[0] != 0 {
		before := s.best
		s.pairTry(0, 0)
		x := s.best[0]
		dir := direction(x)
		search(func(k int64) bool {
			v := dir * (absDistance(x) >> k)
			return s.pairTry(v, v)
		})
		for _, step := range []int64{2, 1} {
			if s.best[0] != 0 {
				search(func(k int64) bool {
					v := s.best[0] - dir*k*step
					return s.pairTry(v, v)
				})
			}
		}
		if slices.Equal(before, s.best) {
			return
		}
	}
}
func (s *reducer) pairTrivial() {
	for {
		before := s.best
		s.replace(0, 0, reduce)
		s.replace(1, 0, reduce)
		if slices.Equal(before, s.best) {
			return
		}
	}
}
func (s *reducer) pairReorder() {
	a, b := s.best[0], s.best[1]
	if rank(b) >= rank(a) {
		return
	}
	if a <= s.clone.second {
		s.pairTry(b, a)
		return
	}
	// Both integer spans try the donor that no longer fits.
	for range 2 {
		if s.attempt([]int64{b, min(1, s.clone.second)}, continuation) {
			break
		}
	}
}
func (s *reducer) pairDeletions() {
	cut := func(xs []int64) {
		if len(xs) > 0 && xs[0] > s.hi {
			xs = []int64{min(1, s.hi)}
		}
		tc := newCase(nil, nestedTape(s.clone.depth, s.tape(xs)))
		tc.partialClone = true
		e := s.clone.evaluate(tc, "shrink")
		e["accepted"] = false
		s.trace = append(s.trace, e)
	}
	cut(nil)
	cut(s.best[1:])
	cut(s.best[:1])
	for width := 8; width >= 1; width-- {
		cut(s.best[min(2, width):])
	}
}
func (s *reducer) pairTransfer() {
	for {
		x, y := s.best[0], s.best[1]
		if x == 0 || s.pairTry(0, x+y) {
			return
		}
		low, high := int64(0), absDistance(x)
		for high-low > 1 {
			mid := (high + low) / 2
			v := direction(x) * mid
			if s.pairTry(v, x+y-v) {
				high = mid
			} else {
				low = mid
			}
		}
		if s.best[0] == x {
			return
		}
	}
}
func (s *reducer) pairTogether() {
	x, y := s.best[0], s.best[1]
	search(func(k int64) bool { return k <= absDistance(x) && s.pairTry(x-direction(x)*k, y-direction(x)*k) })
}
func (s *reducer) pairBump() {
	x, y := s.best[0], s.best[1]
	j := s.position(x)
	if j == 0 {
		return
	}
	if x < 0 {
		s.pairTry(-x, -y)
	}
	limit := s.clone.second - s.lo
	for _, a := range slices.Compact([]int64{0, s.at(j - 1)}) {
		s.pairTry(a, y)
		s.pairTry(a, 0)
		if slices.ContainsFunc([]int64{1, 2, 4}, func(k int64) bool {
			b := s.position(y) + k
			return b <= limit && s.pairTry(a, s.at(b))
		}) {
			continue
		}
		for k := int64(1); k <= 128 && k <= limit; k *= 2 {
			s.pairTry(a, s.at(k-1))
			s.pairTry(a, s.at(k))
		}
		s.pairTry(a, s.at(limit))
	}
}

func (s *reducer) pairPasses() {
	zero := func() { s.pairTry(0, 0); s.pairTrivial() }
	signs := func() {
		for i := range 2 {
			s.replace(i, 0, reduce)
			if s.best[i] < 0 {
				s.replace(i, -s.best[i], reduce)
			}
		}
	}
	shorten := func() {
		for i := range 2 {
			s.byIndex(i, 1, probe)
			s.replace(i, s.at(s.choiceLimit(i)-s.lo), probe)
		}
	}
	mutate := func() {
		for i, anchor := range s.best {
			for d := int64(1); d <= 5; d++ {
				s.neighbor(i, anchor, d, probe)
				s.neighbor(i, anchor, -d, probe)
			}
		}
	}
	s.schedule([]func(){s.pairDuplicates, s.pairTrivial, s.pairReorder, s.pairDeletions, zero, signs,
		s.binary, s.bisect, s.pairOffset, s.pairTransfer, s.pairTogether, s.pairBump, shorten, mutate})
}
