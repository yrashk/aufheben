package hegel

import (
	"fmt"
	"math/big"
)

type branchCallback func(*testCase, string) object

func (tc *testCase) reduceBranches(r *stream, trace []object, eval branchCallback) ([]any, []object) {
	if s := tc.cloneReducer(r); s != nil {
		s.trace = trace
		s.clone.evaluate = eval
		best := s.reduceClone()
		return best, s.trace
	}
	if tc.interleaved || len(tc.nodes) != 2 || len(tc.children) != 2 {
		return nil, trace
	}
	d := siblingReducer{r: r, trace: trace, eval: eval, cache: make(map[[2]string]string)}
	for i := range 2 {
		child := tc.children[i]
		if len(child.nodes) != 1 || child.nodes[0].Kind != "integer" {
			return nil, trace
		}
		n := child.nodes[0]
		if scalarLeaf(n, 1, r) == nil {
			return nil, trace
		}
		d.leaves[i] = n
		d.best[i] = n.Value
	}
	best := d.run()
	return best, d.trace
}

// Coordinates are always in creation order. The callback decides which
// sibling to draw from first, including when the other branch is empty.
type siblingReducer struct {
	r      *stream
	trace  []object
	eval   branchCallback
	leaves [2]node
	best   [2]any
	cache  map[[2]string]string
}

func siblingTape(pair ...any) []any {
	tape := make([]any, len(pair))
	for i, v := range pair {
		var items []any
		if v != nil {
			items = []any{v}
		}
		tape[i] = cloneRecord{items}
	}
	return tape
}

func pairKey(pair [2]any) [2]string {
	return [2]string{asBig(pair[0]).String(), asBig(pair[1]).String()}
}

func (d *siblingReducer) interrupt(pair ...any) {
	tc := newCase(nil, siblingTape(pair...))
	tc.partialClone = true
	e := d.eval(tc, "shrink")
	e["accepted"] = false
	d.trace = append(d.trace, e)
}

// Before the first deletion the reference resolves the donor against
// the receiving bounds. A cached prefix skips both deletion attempts.
func (d *siblingReducer) structural(first bool) {
	a, b := d.best[0], d.best[1]
	prefix := asBig(b)
	c := d.leaves[0].Constraints
	lo, hi := asBig(c["min_value"]), asBig(c["max_value"])
	if first && (prefix.Cmp(lo) < 0 || prefix.Cmp(hi) > 0) {
		other := d.leaves[1].Constraints
		center := clampBig(new(big.Int), asBig(other["min_value"]), asBig(other["max_value"]))
		prefix = new(big.Int).Set(clampBig(new(big.Int), lo, hi))
		if asBig(b).Cmp(center) != 0 && lo.Cmp(hi) < 0 {
			if prefix.Cmp(hi) < 0 {
				prefix.Add(prefix, big.NewInt(1))
			} else {
				prefix.Sub(prefix, big.NewInt(1))
			}
		}
	}
	known := false
	for key := range d.cache {
		if key[0] == prefix.String() {
			known = true
			break
		}
	}
	if !known {
		d.interrupt(b)
		d.interrupt(b)
	}
	if asBig(a).Cmp(asBig(b)) == 0 {
		d.interrupt(nil, nil)
	}
	d.interrupt(nil, nil)
	d.interrupt(nil, b)
	d.interrupt(a, nil)
}

func (d *siblingReducer) descend() {
	for i, n := range d.leaves {
		n.Value = d.best[i]
		s := scalarLeaf(n, 1, d.r)
		s.trace = d.trace
		// A scalar probe can be reused only if the other coordinate agrees.
		other := asBig(d.best[1-i]).String()
		for key, status := range d.cache {
			if key[1-i] != other {
				continue
			}
			x, _ := new(big.Int).SetString(key[i], 10)
			xs := []int64{s.distance(x)}
			s.seen[fmt.Sprint(xs)] = xs
			s.clone.cache[key[i]] = object{"verdict": status}
		}
		s.clone.evaluate = func(child *testCase, phase string) object {
			items := child.prefix[0].(cloneRecord).children
			pair := d.best
			pair[i] = nil
			if len(items) > 0 {
				pair[i] = items[0]
			}
			trial := newCase(nil, siblingTape(pair[:]...))
			trial.partialClone = child.partialClone
			e := d.eval(trial, phase)
			if !trial.partialClone {
				d.cache[pairKey(pair)] = e["verdict"].(string)
			}
			return e
		}
		s.scalar()
		d.trace = s.trace
		d.best[i] = s.restore(s.best[0])
	}
}

func (d *siblingReducer) run() []any {
	tape := siblingTape(d.best[:]...)
	for range 5 {
		e := d.eval(newCase(nil, tape), "unreported")
		if e["verdict"] != "fail" {
			return tape
		}
		e["choice_nodes"] = nil
		d.trace = append(d.trace, e)
	}
	initial := pairKey(d.best)
	d.cache[initial] = "fail"
	d.structural(true)
	for {
		prior := pairKey(d.best)
		d.descend()
		if prior == pairKey(d.best) {
			break
		}
	}
	if pairKey(d.best) != initial {
		d.descend()
		d.structural(false)
	}
	return siblingTape(d.best[:]...)
}
