package hegel

import (
	"fmt"
	"math/big"
	"slices"
)

// A scalar branch has exactly one child at each level and one terminal
// integer. Reuse the scalar ordering and cache, but execute each new
// candidate against the full nested tape.
type cloneScalar struct {
	depth    int
	pair     bool
	second   int64
	evaluate func(*testCase, string) object
	cache    map[string]object
}

func (tc *testCase) cloneReducer(r *stream) *reducer {
	leaf := tc
	for len(leaf.nodes) == 1 && leaf.children[0] != nil {
		leaf = leaf.children[0]
	}
	if leaf.depth > 0 && len(leaf.nodes) == 2 {
		return pairLeaf(leaf, r)
	}
	if leaf.depth == 0 || len(leaf.nodes) != 1 || leaf.nodes[0].Kind != "integer" {
		return nil
	}
	return scalarLeaf(leaf.nodes[0], leaf.depth, r)
}

func scalarLeaf(n node, depth int, r *stream) *reducer {
	lo, hi := asBig(n.Constraints["min_value"]), asBig(n.Constraints["max_value"])
	origin := clampBig(new(big.Int), lo, hi)
	if !new(big.Int).Sub(hi, origin).IsInt64() || !new(big.Int).Sub(origin, lo).IsInt64() {
		return nil
	}
	s := &reducer{origin: origin, reflected: hi.Sign() < 0, r: r, changed: map[int]bool{},
		clone: &cloneScalar{depth: depth, cache: map[string]object{}}}
	s.lo, s.hi = s.distance(lo), s.distance(hi)
	if s.reflected {
		s.lo, s.hi = s.hi, s.lo
	}
	s.best = []int64{s.distance(asBig(n.Value))}
	s.checkpoint = s.best
	s.seen = map[string][]int64{fmt.Sprint(s.best): s.best}
	return s
}

func nestedTape(depth int, items []any) []any {
	for range depth {
		items = []any{cloneRecord{items}}
	}
	return items
}

func (c *cloneScalar) trial(v any) object {
	key := asBig(v).String()
	if event, ok := c.cache[key]; ok {
		return event
	}
	tape := nestedTape(c.depth, []any{v})
	e := c.evaluate(newCase(nil, tape), "shrink")
	c.cache[key] = e
	return e
}

// Interrupted deletions are observable even when the same prefix was
// already tried. A singleton has one direct deletion and eight chunk sizes.
func (s *reducer) interruptClone(level int) {
	tc := newCase(nil, nestedTape(level, nil))
	tc.partialClone = true
	e := s.clone.evaluate(tc, "shrink")
	e["accepted"] = false
	s.trace = append(s.trace, e)
}
func (s *reducer) deleteClone(level int) {
	if level > 0 {
		for range 9 {
			s.interruptClone(level)
		}
	}
}
func (s *reducer) descendClone(level int) {
	if level == s.clone.depth {
		if s.clone.pair {
			s.pairPasses()
		} else {
			s.scalar()
		}
		return
	}
	s.schedule([]func(){
		func() { s.deleteClone(level) },
		func() { s.interruptClone(level + 1) },
		func() {
			for {
				before := s.best
				s.descendClone(level + 1)
				if slices.Equal(before, s.best) {
					break
				}
			}
		},
	})
}

func (s *reducer) reduceClone() []any {
	tape := nestedTape(s.clone.depth, s.tape(s.best))
	for range 5 {
		e := s.clone.evaluate(newCase(nil, tape), "unreported")
		if e["verdict"] != "fail" {
			return tape
		}
		e["choice_nodes"] = nil
		s.trace = append(s.trace, e)
	}
	key := fmt.Sprint(s.best)
	if !s.clone.pair {
		key = asBig(s.restore(s.best[0])).String()
	}
	s.clone.cache[key] = object{"verdict": "fail"}
	s.descendClone(0)
	return nestedTape(s.clone.depth, s.tape(s.best))
}

func shrinkStream(p object, trace []object, tc *testCase, r *stream) ([]object, object) {
	best, trace := tc.reduceBranches(r, trace, func(trial *testCase, phase string) object { return trial.event(p, phase) })
	if best == nil {
		panic("unsupported clone reduction")
	}
	encoded, err := blob(best)
	if err != nil {
		panic(err)
	}
	final := newCase(nil, best).event(p, "final")
	if final["verdict"] != "fail" {
		panic(errDidNotReproduce)
	}
	return append(trace, final), object{"status": "fail", "blob": encoded, "draws": final["draws"]}
}
