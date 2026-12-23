package hegel

import (
	"errors"
	"fmt"
	"math"
	"math/big"
	"reflect"
)

type label uint64
type span struct{ start, end int }
type frame struct{ group, index int }
type object = map[string]any
type node struct {
	Kind        string `json:"type"`
	Value       any    `json:"value"`
	Forced      bool   `json:"was_forced"`
	Constraints object `json:"constraints"`
}
type testCase struct {
	children     map[int]*testCase
	depth        int
	partialClone bool
	interleaved  bool
	childSpans   []any
	rng          *stream
	counted      *countSpec
	drawLimit    int
	nodes        []node
	prefix       []any
	forcedSlots  []int
	groups       [][]span
	labels       map[label]int
	stack        []frame
	wantsOutput  bool
	notes        []string
	events       map[string][]float64
	targets      map[string]float64
}

func newCase(r *stream, prefix []any) *testCase {
	return &testCase{rng: r, prefix: prefix, nodes: []node{}, labels: make(map[label]int)}
}
func (tc *testCase) native() *testCase { return tc }
func (tc *testCase) startSpan(l label) error {
	if tc.partialClone && len(tc.nodes) >= len(tc.prefix) {
		tc.abort(errAssume)
	}
	i, ok := tc.labels[l]
	if !ok {
		i = len(tc.groups)
		tc.labels[l] = i
		tc.groups = append(tc.groups, nil)
	}
	tc.stack = append(tc.stack, frame{i, len(tc.groups[i])})
	tc.groups[i] = append(tc.groups[i], span{len(tc.nodes), 0})
	return nil
}
func (tc *testCase) stopSpan(discard bool) error {
	f := tc.stack[len(tc.stack)-1]
	tc.stack = tc.stack[:len(tc.stack)-1]
	tc.groups[f.group][f.index].end = len(tc.nodes)
	return nil
}
func (tc *testCase) inSpan() bool { return len(tc.stack) > 0 }
func (tc *testCase) reportDraw(_ int, v any) {
	if tc.wantsOutput {
		tc.Note(fmt.Sprintf("draw = %v", v))
	}
}
func (tc *testCase) Note(s string)     { tc.notes = append(tc.notes, s) }
func (tc *testCase) Log(xs ...any)     { tc.Note(fmt.Sprint(xs...)) }
func (tc *testCase) Event(name string) { tc.EventValue(name, 1) }
func (tc *testCase) EventValue(name string, value float64) {
	if math.IsNaN(value) || math.IsInf(value, 0) {
		tc.abort(errors.New("nonfinite event value"))
	}
	if tc.events == nil {
		tc.events = make(map[string][]float64)
	}
	tc.events[name] = append(tc.events[name], value)
}
func (tc *testCase) Target(value float64, name string) {
	if math.IsNaN(value) || math.IsInf(value, 0) {
		tc.abort(errors.New("nonfinite target"))
	}
	if tc.targets == nil {
		tc.targets = make(map[string]float64)
	}
	tc.targets[name] = value
}

var errAssume = errors.New("rejected")

type failureInvocationError string

func (f failureInvocationError) Error() string { return string(f) }

type signal struct{ err error }

func (tc *testCase) abort(err error) { panic(signal{err}) }
func (tc *testCase) Assume(ok bool) {
	if !ok {
		tc.abort(errAssume)
	}
}
func (tc *testCase) Fail()    { tc.FailNow() }
func (tc *testCase) FailNow() { tc.abort(failureInvocationError("property failed")) }
func (t *T) Fail()            { t.testCase.Fail() }
func (t *T) FailNow()         { t.testCase.FailNow() }
func (tc *testCase) Errorf(format string, args ...any) {
	tc.abort(failureInvocationError(fmt.Sprintf(format, args...)))
}
func (tc *testCase) invoke(fn func(TestCase)) (err error) {
	defer func() {
		tc.collectChildren()
		if p := recover(); p != nil {
			if s, ok := p.(signal); ok {
				err = s.err
			} else {
				panic(p)
			}
		}
	}()
	fn(tc)
	return nil
}
func intNode(lo, hi, v int64) node {
	return node{"integer", v, false, object{"min_value": lo, "max_value": hi, "weights": nil, "shrink_towards": int64(0)}}
}
func boolNode(q float64, v, forced bool) node { return node{"boolean", v, forced, object{"p": q}} }
func (tc *testCase) integer(lo, hi int64, dep bool) int64 {
	tc.startSpan(labelFromName("int"))
	defer tc.stopSpan(false)
	return tc.rawInteger(lo, hi, dep)
}
func (tc *testCase) rawInteger(lo, hi int64, dep bool) int64 {
	var v int64
	if i := len(tc.nodes); i < len(tc.prefix) {
		x, ok := tc.prefix[i].(int64)
		if ok && lo <= x && x <= hi {
			v = x
		} else {
			v = min(hi, max(lo, 0))
			if !dep && lo != hi {
				if v < hi {
					v++
				} else {
					v--
				}
			}
		}
	} else {
		v = tc.rng.integer(lo, hi)
	}
	tc.nodes = append(tc.nodes, intNode(lo, hi, v))
	return v
}
func (tc *testCase) boolean(q float64, forced, v, coll bool) bool {
	if coll && forced && tc.rng == nil {
		tc.forcedSlots = append(tc.forcedSlots, len(tc.nodes))
	}
	if !forced {
		if i := len(tc.nodes); i < len(tc.prefix) {
			v = tc.prefix[i] != false
		} else if tc.rng != nil {
			if coll {
				v = tc.rng.coin(q)
			} else {
				v = tc.rng.word() < uint64(q*0x1p64)
			}
		}
	}
	tc.nodes = append(tc.nodes, boolNode(q, v, forced))
	return v
}
func probability(a, b int) float64 {
	if a == b {
		return .99
	}
	return 1 - 1/(2+min(float64(max(a, 5)), float64(b-a)/2))
}

type collection struct {
	tc                *testCase
	a, b, n, rejected int
	err               error
}

func (tc *testCase) newCollection(a int, limit *int) (*collection, error) {
	b := math.MaxInt
	if limit != nil {
		b = *limit
	}
	return &collection{tc: tc, a: a, b: b}, nil
}
func (c *collection) More() bool {
	stop := c.rejected > max(3, 2*c.n)
	if stop && c.n < c.a {
		c.err = errAssume
		return false
	}
	if c.a == c.b {
		if c.n >= c.b {
			return false
		}
	} else if !c.tc.boolean(probability(c.a, c.b), stop || c.n >= c.b || c.n < c.a, c.n < c.a, true) {
		return false
	}
	c.n++
	return true
}
func (c *collection) Reject(_ string) { c.n--; c.rejected++ }
func (c *collection) Err() error      { return c.err }
func (tc *testCase) tape() []any {
	vs := make([]any, len(tc.nodes))
	for i, n := range tc.nodes {
		if child := tc.children[i]; child != nil {
			vs[i] = cloneRecord{child.tape()}
		} else {
			vs[i] = n.Value
		}
	}
	return vs
}

// A failure may occur before the last recorded choice. Validate only the
// consumed prefix on replay, but require exact shape for shrink candidates.
func (tc *testCase) matchesReplay(prefix []any) bool {
	// Forced decisions claim a position even if the source lacks that final
	// choice. Normalize only those slots, without changing the saved tape.
	if len(tc.forcedSlots) != 0 {
		prefix = append([]any(nil), prefix...)
		for _, i := range tc.forcedSlots {
			if i > len(prefix) {
				return false
			}
			if i == len(prefix) {
				prefix = append(prefix, tc.nodes[i].Value)
			} else {
				prefix[i] = tc.nodes[i].Value
			}
		}
	}
	return len(tc.nodes) <= len(prefix) && tc.matchSlots(prefix[:len(tc.nodes)], true)
}
func (tc *testCase) matches(prefix []any) bool {
	return tc.matchSlots(prefix, false)
}

// Replay consumes a prefix at every level. Shrink trials still require
// exact tapes, including nested children.
func (tc *testCase) matchSlots(prefix []any, replay bool) bool {
	if len(tc.nodes) != len(prefix) {
		return false
	}
	for i, n := range tc.nodes {
		if child := tc.children[i]; child != nil {
			record, ok := prefix[i].(cloneRecord)
			if !ok {
				return false
			}
			if replay {
				if !child.matchesReplay(record.children) {
					return false
				}
			} else if !child.matches(record.children) {
				return false
			}
			continue
		}
		if n.Kind == "integer" {
			switch prefix[i].(type) {
			case int64, uint64, *big.Int:
				if asBig(n.Value).Cmp(asBig(prefix[i])) == 0 {
					continue
				}
			}
		}
		if !reflect.DeepEqual(n.Value, prefix[i]) {
			return false
		}
	}
	return true
}

func (tc *testCase) unsigned(lo, hi uint64) uint64 {
	tc.startSpan(labelFromName("int"))
	defer tc.stopSpan(false)
	var x uint64
	if i := len(tc.nodes); i < len(tc.prefix) {
		switch v := tc.prefix[i].(type) {
		case *big.Int:
			// Scalar shrink candidates can be wider than int64 even when
			// the generator bounds and the recorded value fit uint64.
			if v.IsUint64() {
				x = v.Uint64()
			}
		case uint64:
			x = v
		case int64:
			if v >= 0 {
				x = uint64(v)
			}
		}
		if x < lo || x > hi {
			x = lo
		}
	} else {
		x = sampleInteger(tc.rng, lo, hi, unsignedSpecial, unsignedDiffuse, 0, 0x1p64)
	}
	tc.nodes = append(tc.nodes, node{"integer", x, false, object{"min_value": lo, "max_value": hi, "weights": nil, "shrink_towards": int64(0)}})
	return x
}
