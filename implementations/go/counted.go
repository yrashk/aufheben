package hegel

import (
	"fmt"
	"math/bits"
	"slices"
)

type countSpec struct {
	hi    int
	sized bool
}

func (c countSpec) bound(n int) int {
	if c.sized {
		return c.hi / max(1, n)
	}
	return c.hi
}

// DrawCounted draws a length in [0, maximum] followed by that many integers.
// With sized enabled the maximum element is maximum divided by the length.
func DrawCounted(t TestCase, maximum int, sized bool) []int {
	tc := t.native()
	spec := countSpec{maximum, sized}
	if len(tc.nodes) == 0 {
		tc.counted = &spec
	}
	draw := func(hi int) int {
		if tc.drawLimit > 0 && len(tc.nodes) >= tc.drawLimit {
			tc.abort(errAssume)
		}
		return int(tc.intDraw(0, int64(hi), false))
	}
	n := draw(maximum)
	xs := make([]int, 0, min(n, 256))
	for range n {
		xs = append(xs, draw(spec.bound(n)))
	}
	return xs
}

func shrinkCounted(p object, trace []object, r *stream) ([]object, object) {
	spec := countSpec{int(p["hi"].(int64)), p["sized"] == true}
	initial := trace[len(trace)-1]["draws"].([]any)
	if p["kind"] == "counted-sum" && p["fail_at"] == int64(1) && (len(initial) < 2 || initial[1] == int64(0)) {
		panic("unit reduction requires a positive first reading")
	}
	if p["fail_at"].(int64) > 0 && spec.hi > 10 {
		panic("unsupported positive count minimum above maximum ten")
	}
	best := spec.reduce(initial, r, func(tc *testCase, phase string, eligible bool) bool {
		e := tc.event(p, phase)
		failure := e["verdict"] == "fail"
		if phase == "unreported" {
			e["choice_nodes"] = nil
		} else {
			e["accepted"] = eligible && failure
		}
		trace = append(trace, e)
		return failure
	})
	encoded, err := blob(best)
	if err != nil {
		panic(err)
	}
	final := newCase(nil, best).event(p, "final")
	return append(trace, final), object{"status": "fail", "draws": best, "blob": encoded}
}

type countReducer struct {
	countSpec
	initial, best []int
	rng           *stream
	evaluate      func(*testCase, string, bool) bool
}

func countValues(xs []any) []int {
	vs := make([]int, len(xs))
	for i, x := range xs {
		vs[i] = int(x.(int64))
	}
	return vs
}
func countTape(xs []int) []any {
	vs := make([]any, len(xs))
	for i, x := range xs {
		vs[i] = int64(x)
	}
	return vs
}
func countZeros(k int) []int            { xs := make([]int, k+1); xs[0] = k; return xs }
func countSet(xs []int, i, v int) []int { ys := slices.Clone(xs); ys[i] = v; return ys }

func (c countSpec) reduce(initial []any, r *stream, evaluate func(*testCase, string, bool) bool) []any {
	for range 5 {
		if !evaluate(newCase(nil, initial), "unreported", false) {
			return initial
		}
	}
	xs := countValues(initial)
	d := countReducer{c, xs, xs, r, evaluate}
	d.run()
	return countTape(d.best)
}

// Every probe re-enters the callback. Only continuation probes can draw
// beyond the supplied prefix. A failing diagnostic probe is not an adoption.
func (d *countReducer) probe(xs []int, extra int, adopt bool) ([]int, bool) {
	var rng *stream
	if extra > 0 {
		rng = d.rng.spawn()
	}
	tc := newCase(rng, countTape(xs))
	tc.drawLimit = len(xs) + extra
	failure := d.evaluate(tc, "shrink", adopt)
	if tc.counted == nil || len(tc.nodes) != int(tc.nodes[0].Value.(int64))+1 {
		return nil, false
	}
	values := countValues(tc.tape())
	if failure && slices.Compare(values, d.best) < 0 {
		d.best = values
	}
	return values, failure
}

func (d *countReducer) run() {
	n := d.initial[0]
	if n > 10 {
		for i, v := range d.initial {
			if v > 0 && v <= 10 {
				d.probe(countSet(d.initial, i, 0), 0, false)
			}
		}
		best := slices.Clone(d.initial)
		for _, v := range d.initial {
			if v == 0 || frequency(best, v) < 2 {
				continue
			}
			if v == n {
				break
			}
			for i, x := range best {
				if x == v {
					best[i] = 0
				}
			}
			d.probe(best, 0, true)
		}
	}
	empty := n == 0
	if !empty {
		_, empty = d.probe([]int{0}, 0, n > 10)
	}
	if empty {
		rounds := 1
		if n > 10 {
			rounds++
		}
		for range rounds {
			if d.hi > 0 {
				for _, k := range slices.Compact([]int{1, d.hi}) {
					d.probe([]int{k}, 16, false)
				}
			}
			for range 6 {
				for k := 2; k < min(6, d.hi); k++ {
					if k != n {
						d.probe([]int{k}, 0, false)
					}
				}
			}
		}
		return
	}
	if d.hi > 10 {
		return
	}
	// Test shorter suffixes, with three independent continuations per miss.
	var prior [][]int
	k := 1
	for ; k < n; k++ {
		prefix := countSet(d.initial[:k+1], 0, k)
		prior = append(prior, prefix)
		if _, fail := d.probe(prefix, 0, true); fail {
			break
		}
		for range 3 {
			vs, _ := d.probe([]int{k}, 16, false)
			prior = append(prior, vs)
		}
	}
	d.positive(k, prior)
}

func frequency(xs []int, v int) int {
	n := 0
	for _, x := range xs {
		if x == v {
			n++
		}
	}
	return n
}

// Positive minima use distinct passes for a single element, a pair,
// and a longer suffix. Cache complete tapes separately from overruns.
type countPass struct {
	*countReducer
	seen    map[string]bool
	history [][]int
}

func (d *countPass) mark(xs []int) bool {
	key := fmt.Sprint(xs)
	if d.seen[key] {
		return false
	}
	d.seen[key] = true
	d.history = append(d.history, xs)
	return true
}

func (d *countPass) attempt(xs []int, adopt bool) {
	if d.mark(xs) {
		d.probe(xs, 0, adopt)
	}
}

func (reducer *countReducer) positive(k int, prior [][]int) {
	d := countPass{countReducer: reducer, seen: map[string]bool{}}
	bound := d.bound(k)
	switch k {
	case 1:
		a := d.initial[1]
		d.mark([]int{1, a})
		if a != 0 {
			d.probe([]int{1, 0}, 0, false)
		}
		if d.best[1] > 1 {
			if a != d.initial[0] {
				for range 2 {
					d.probe([]int{a}, 0, false)
				}
			}
			d.attempt([]int{1, 1}, true)
		}
	case 2:
		a, b := d.initial[1], d.initial[2]
		short := map[int]bool{}
		for _, xs := range prior {
			if xs[0] == 1 {
				short[xs[1]] = true
			}
		}
		shorter := func(v int) {
			if !short[v] && v <= bound {
				short[v] = true
				d.probe([]int{1, v}, 0, false)
			}
		}
		if a != 0 {
			d.probe([]int{2, 0, b}, 0, false)
		}
		if b != 0 {
			d.probe([]int{2, a, 0}, 0, false)
		}
		if a == 2 {
			shorter(1)
		}
		if a*b != 0 {
			d.probe([]int{2, 0, 0}, 0, true)
		}
		for _, v := range []int{0, 1, 2, 4, 3, 7, 8, bound} {
			shorter(v)
		}
		d.mark([]int{2, a, 0})
		d.mark([]int{2, 0, b})
	default:
		d.groups(k, prior)
	}
	d.sweep(k)
}

func (d *countPass) groups(k int, prior [][]int) {
	bound := d.bound(k)
	for _, xs := range prior {
		d.mark(xs)
	}
	d.mark(d.initial)
	best := countSet(d.initial[:k+1], 0, k)
	for i := 1; i <= k; i++ {
		d.attempt(countSet(best, i, 0), false)
	}
	// Coalesce repeated elements, including repetitions of the count.
	for {
		before := best
		for i, v := range before {
			if v == k && i > 0 {
				continue
			} // Process each count group once per pass.
			if v == 0 || frequency(best, v) < 2 {
				continue
			}
			if v == k {
				for _, n := range []int{k / 2, k - 2, k - 1} {
					xs := slices.Clone(best[:n+1])
					for i, x := range xs {
						if x == k {
							xs[i] = n
						}
					}
					d.attempt(xs, false)
				}
			}
			if frequency(best[1:], v) >= 2 {
				best = slices.Clone(best)
				for i, x := range best {
					if i > 0 && x == v {
						best[i] = 0
					}
				}
				d.attempt(best, true)
			}
		}
		if slices.Equal(before, best) {
			break
		}
	}
	for i := 1; i <= k; i++ {
		best = countSet(best, i, 0)
		d.attempt(best, true)
	}
	for i := max(1, k-8); i < k; i++ {
		prefix := countZeros(k - 1)[:i+1]
		if !slices.ContainsFunc(d.history, func(xs []int) bool { return len(xs) >= len(prefix) && slices.Equal(xs[:len(prefix)], prefix) }) {
			d.attempt(prefix, false)
		}
	}
	masked := k - (1 << (bits.Len(uint(k)) - 1))
	for _, n := range []int{1, masked, k / 2, k / 3, k / 5, k / 7, k / 10, k - 2, k - 1} {
		if n > 0 {
			d.attempt(countZeros(n), false)
		}
	}
	// Try moving the amount removed from the count into an element.
	for i := 0; i < min(8, k); i++ {
		for n := k / 2; n < k; n = max(n+1, (k+n)/2) {
			if i == 0 {
				d.attempt(countZeros(n), false)
			} else if i <= n && k-n <= bound {
				d.attempt(countSet(countZeros(n), i, k-n), false)
			}
		}
	}
	for i := 1; i < min(4, k); i++ {
		for _, v := range []int{2, 4, 3, 7, 8, bound} {
			if v <= bound {
				d.attempt(countSet(countZeros(k-1), i, v), false)
			}
		}
	}
}
func (d *countPass) sweep(k int) {
	bound := d.bound(k)
	base := d.best
	floor := base[1]
	changed := !slices.Equal(d.initial[1:k+1], base[1:])
	rounds := 1
	if changed {
		rounds++
	}
	elements := func(values []int, extra int) {
		for i := 1; i <= k; i++ {
			for _, v := range values {
				xs := countSet(base, i, v)
				if d.mark(xs) {
					d.probe(xs, extra, false)
				}
			}
		}
	}
	var small []int
	for v := floor + 1; v <= min(floor+5, bound); v++ {
		small = append(small, v)
	}
	for range rounds {
		for _, n := range slices.Compact([]int{k + 1, d.hi}) {
			if n > k && n <= d.hi {
				d.probe(countSet(base, 0, n), 16, false)
			}
		}
		elements([]int{min(floor+1, bound), bound}, 16)
		for range 6 {
			for delta := 1; delta <= 5; delta++ {
				n := k + delta
				if n <= d.hi {
					if n != k+1 && n != d.hi && (n != d.initial[0] || changed) {
						d.probe(countSet(base, 0, n), 0, false)
					}
					if d.bound(n) != bound {
						for range 5 {
							d.probe([]int{n}, k, false)
						}
					}
				}
				if k >= 3 && k > delta {
					d.attempt(countZeros(k-delta), false)
				}
			}
			elements(small, 0)
		}
	}
}
