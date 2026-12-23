package hegel

import (
	"errors"
	"fmt"
)

const (
	defaultRecursiveMaxDepth  = 32
	defaultRecursiveMaxLeaves = 100
)

// RecursiveGenerator generates recursively defined values within configurable
// depth and leaf limits. Invalid limits panic when the generator is drawn.
type RecursiveGenerator[T any] struct {
	leaf      Generator[T]
	branch    func(Generator[T]) Generator[T]
	maxDepth  int
	maxLeaves int
}

// Recursive returns a generator for recursively defined values.
//
// The leaf generator produces terminal values. The branch function receives a
// generator for child values and returns a generator that combines its children.
// The default maximum depth is 32 and the default leaf budget is 100.
func Recursive[T any](leaf Generator[T], branch func(Generator[T]) Generator[T]) RecursiveGenerator[T] {
	return RecursiveGenerator[T]{
		leaf:      leaf,
		branch:    branch,
		maxDepth:  defaultRecursiveMaxDepth,
		maxLeaves: defaultRecursiveMaxLeaves,
	}
}

// MaxDepth sets the maximum number of nested branches. Zero generates only
// leaves. The default is 32.
func (g RecursiveGenerator[T]) MaxDepth(n int) RecursiveGenerator[T] {
	g.maxDepth = n
	return g
}

// MaxLeaves sets the maximum number of leaves in one generated value. The
// default is 100.
func (g RecursiveGenerator[T]) MaxLeaves(n int) RecursiveGenerator[T] {
	g.maxLeaves = n
	return g
}

var errLeafBudget = errors.New("leaf budget exceeded")

type recursion struct {
	depth, maximum, target, leaves, retries, reprices int
	children, branches                                int
	open                                              []int
}

func (s *recursion) arity() float64 { return (.5 + float64(s.children)) / (.25 + float64(s.branches)) }
func (s *recursion) effective() int { return max(1, s.target>>s.retries) }
func (s *recursion) price(tail bool) float64 {
	n := float64(max(2, min(s.effective(), 1<<32)))
	if tail {
		n = 2
	}
	k := max(1, s.arity()+float64(s.retries))
	return min(.95, (n-1)/(n*k-1))
}
func (s *recursion) profile(tail float64) (int, float64, float64) {
	grow := .95
	if s.depth == 0 {
		return 0, tail, 1
	}
	arity, target := s.arity(), float64(s.effective())
	level := func(x float64) float64 { return (1 - grow) + grow*arity*x }
	lo := (1 - tail) / (1 - tail*arity)
	hi := level(lo)
	boundary := 0
	for hi < target && boundary < min(4096, s.depth) {
		next := level(hi)
		if next-hi < 1e-9 {
			break
		}
		lo, hi = hi, next
		boundary++
	}
	if hi <= target {
		return boundary, grow, hi
	}
	if lo >= target {
		return boundary, tail, lo
	}
	return boundary, tail + (grow-tail)*((target-lo)/(hi-lo)), target
}
func (s *recursion) branch(tc *testCase, depth int) bool {
	if depth > 0 {
		s.open[depth-1]++
	}
	q := 0.0
	if depth < s.depth {
		q = s.price(true)
		if s.effective() != 1 {
			boundary, middle, _ := s.profile(q)
			if depth < boundary {
				q = .95
			} else if depth == boundary {
				q = middle
			}
		}
	}
	tc.startSpan(labelFromName("bool"))
	defer tc.stopSpan(false)
	if q == 0 && tc.rng == nil {
		tc.forcedSlots = append(tc.forcedSlots, len(tc.nodes))
	}
	return tc.boolean(q, q == 0, false, false)
}
func (tc *testCase) leafTarget(maximum int) int {
	if maximum < 2 {
		return 1
	}
	tc.startSpan(labelFromName("bool"))
	large := tc.boolean(.75, false, false, false)
	tc.stopSpan(false)
	if !large {
		return 1
	}
	tc.startSpan(labelFromName("int"))
	defer tc.stopSpan(false)
	n := int64(2)
	if i := len(tc.nodes); i < len(tc.prefix) {
		x, ok := tc.prefix[i].(int64)
		if !ok || x < 2 || x > int64(maximum) {
			x = min(3, int64(maximum))
		}
		n = x
	} else if tc.rng != nil {
		n = int64(tc.rng.between(2, uint64(maximum)))
	}
	tc.nodes = append(tc.nodes, intNode(2, int64(maximum), n))
	return int(n)
}
func (s *recursion) finish(tc *testCase, initial float64) bool {
	retry := s.price(false)-initial > .05
	if target := s.effective(); target != 1 {
		_, _, reachable := s.profile(0)
		retry = s.leaves*2 < target && float64(target) <= 2*reachable
	}
	forced := s.reprices >= 2
	if forced {
		if tc.rng == nil {
			tc.forcedSlots = append(tc.forcedSlots, len(tc.nodes))
		}
		retry = false
	} else if i := len(tc.nodes); i < len(tc.prefix) {
		// Explicit replay has no RNG, but retains abandoned trees.
		retry = tc.prefix[i] != false
	} else if tc.rng == nil {
		retry = false
	}
	tc.startSpan(labelFromName("bool"))
	tc.nodes = append(tc.nodes, boolNode(.5, retry, forced))
	tc.stopSpan(false)
	if retry {
		s.reprices++
	}
	return !retry
}
func (g RecursiveGenerator[T]) draw(tc TestCase) (T, error) {
	var zero T
	if g.maxDepth < 0 {
		return zero, fmt.Errorf("max_depth=%d must be non-negative", g.maxDepth)
	}
	if g.maxLeaves < 0 {
		return zero, fmt.Errorf("max_leaves=%d must be non-negative", g.maxLeaves)
	}
	t := tc.native()
	state := recursion{depth: g.maxDepth, maximum: g.maxLeaves, target: t.leafTarget(g.maxLeaves)}
	var visit func(TestCase, int) (T, error)
	visit = func(ctx TestCase, level int) (T, error) {
		if !state.branch(t, level) {
			if state.leaves >= state.maximum {
				return zero, errLeafBudget
			}
			state.leaves++
			return draw(ctx, g.leaf)
		}
		state.open = append(state.open, 0)
		child := subtreeGenerator[T](func(c TestCase) (T, error) { return visit(c, level+1) })
		value, err := draw(ctx, g.branch(child))
		if err == nil {
			state.children += state.open[level]
			state.branches++
			state.open = state.open[:level]
		}
		return value, err
	}
	base := len(t.stack)
	for ; state.retries < 9; state.retries++ {
		state.leaves = 0
		state.open = nil
		initial := state.price(false)
		var result T
		err := t.invoke(func(TestCase) {
			x, e := visit(tc, 0)
			if e != nil {
				tc.abort(e)
			}
			result = x
		})
		for len(t.stack) > base {
			t.stopSpan(true)
		}
		if err == errLeafBudget {
			continue
		}
		if err != nil {
			return zero, err
		}
		if state.finish(t, initial) {
			return result, nil
		}
	}
	return zero, errAssume
}

// The root and child draws form one mutation group. Keep leaf callbacks
// separate even when they share the same result type as the subtree.
type subtreeGenerator[T any] func(TestCase) (T, error)

func (g subtreeGenerator[T]) draw(tc TestCase) (T, error) { return g(tc) }
