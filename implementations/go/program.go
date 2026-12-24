package hegel

import (
	"cmp"
	"fmt"
	"math"
	"math/big"
	"reflect"
	"slices"
	"strconv"
	"strings"
)

func labelKey(p object) string {
	k := p["kind"].(string)
	switch k {
	case "weighted":
		// Booleans and WeightedBooleans share a generator type. Group
		// their spans before comparing probability constraints in mutate.
		return "boolean"
	case "branch", "tuple":
		var b strings.Builder
		b.WriteString(k)
		for _, part := range p["parts"].([]any) {
			b.WriteString("(" + labelKey(part.(object)) + ")")
		}
		return b.String()
	case "sequence":
		return k + "(" + labelKey(p["element"].(object)) + ")"
	}
	return k
}
func (tc *testCase) unsignedDraw(lo, hi uint64) uint64 {
	tc.startSpan(labelFromName("integer"))
	defer tc.stopSpan(false)
	return tc.unsigned(lo, hi)
}

func (tc *testCase) intDraw(lo, hi int64, dep bool) int64 {
	tc.startSpan(labelFromName("integer"))
	defer tc.stopSpan(false)
	return tc.integer(lo, hi, dep)
}
func (tc *testCase) draw(p object) any {
	tc.startSpan(labelFromName(labelKey(p)))
	defer tc.stopSpan(false)
	k := p["kind"].(string)
	ints := func() int64 { return tc.intDraw(p["lo"].(int64), p["hi"].(int64), false) }
	makeCollection := func() *collection {
		b := int(p["maximum"].(int64))
		c, _ := tc.newCollection(int(p["minimum"].(int64)), &b)
		return c
	}
	flag := func() any { return tc.draw(object{"kind": "boolean"}) }
	switch k {
	case "float":
		return []string{"f64", fmt.Sprintf("%016x", math.Float64bits(tc.floating(p)))}
	case "uuid":
		if p["allow_nil"] == true && tc.boolean(0.1, false, false, false) {
			return strings.Repeat("0", 32)
		}
		hi, lo := tc.host(64).Uint64(), tc.host(64).Uint64()
		if v := uint64(p["version"].(int64)); v != 0 {
			hi = hi&^0xf000 | v<<12
			lo = lo&^(3<<62) | (1 << 63)
		} else if hi == 0 && lo == 0 {
			lo = 1
		}
		return fmt.Sprintf("%016x%016x", hi, lo)
	case "ipv6":
		if p["mixed"] == true && tc.integer(0, 1, false) == 0 {
			return tc.ipv4(nil).String()
		}
		return fmt.Sprintf("%x", tc.ipv6().As16())
	case "ipv4":
		return tc.ipv4(p).String()
	case "tree":
		leaf := genFunc[any](func(tc TestCase) (any, error) {
			return tc.native().integer(p["lo"].(int64), p["hi"].(int64), false), nil
		})
		tree := Recursive[any](leaf, func(child Generator[any]) Generator[any] {
			return Composite(func(tc TestCase) any { return []any{Draw(tc, child), Draw(tc, child)} })
		}).MaxDepth(int(p["depth"].(int64))).MaxLeaves(int(p["leaves"].(int64)))
		v, err := tree.draw(tc)
		if err != nil {
			tc.abort(err)
		}
		return v
	case "characters":
		g := Characters().Codec(p["codec"].(string)).
			MinCodepoint(rune(p["min_codepoint"].(int64))).MaxCodepoint(rune(p["max_codepoint"].(int64))).
			IncludeCharacters(p["include_characters"].(string)).ExcludeCharacters(p["exclude_characters"].(string))
		v, err := g.draw(tc)
		if err != nil {
			tc.abort(err)
		}
		return v
	case "text", "binary":
		var alphabet *string
		if chars, ok := p["alphabet"].(string); ok {
			alphabet = &chars
		}
		start := len(tc.nodes)
		raw, err := tc.sized(k == "binary", int(p["minimum"].(int64)), int(p["maximum"].(int64)), alphabet)
		if err != nil {
			panic(err)
		}
		if len(tc.nodes) == start {
			return raw
		}
		return tc.nodes[start].Value
	case "integer":
		lo, hi := asBig(p["lo"]), asBig(p["hi"])
		if lo.IsInt64() && hi.IsInt64() {
			return tc.integer(lo.Int64(), hi.Int64(), false)
		}
		if lo.IsUint64() && hi.IsUint64() {
			return tc.unsigned(lo.Uint64(), hi.Uint64())
		}
		return tc.bigInteger(lo, hi)
	case "constant":
		return p["value"]
	case "boolean", "weighted":
		q := 0.5
		if k == "weighted" {
			q = p["p"].(float64)
		}
		tc.startSpan(labelFromName("bool"))
		defer tc.stopSpan(false)
		return tc.boolean(q, q == 0 || q == 1, q == 1, false)
	case "affine":
		return projectInteger(p, ints())
	case "sample", "branch":
		key := "values"
		if k == "branch" {
			key = "parts"
		}
		xs := p[key].([]any)
		x := xs[tc.integer(0, int64(len(xs)-1), false)]
		if k == "sample" {
			return x
		}
		return tc.draw(x.(object))
	case "tuple":
		xs := []any{}
		for _, part := range p["parts"].([]any) {
			xs = append(xs, tc.draw(part.(object)))
		}
		return xs
	case "list", "sequence", "unique", "set":
		c := makeCollection()
		xs := []any{}
		for c.More() {
			var v any
			if k == "sequence" {
				v = tc.draw(p["element"].(object))
			} else {
				v = ints()
			}
			if (k == "unique" || k == "set") && slices.Contains(xs, v) {
				c.Reject("duplicate")
				continue
			}
			xs = append(xs, v)
		}
		if c.Err() != nil {
			tc.abort(c.Err())
		}
		if k == "set" {
			slices.SortFunc(xs, func(a, b any) int { return cmp.Compare(a.(int64), b.(int64)) })
			return []any{"set", xs}
		}
		return xs
	case "flatmap":
		n := ints()
		xs := []any{}
		for range n {
			xs = append(xs, flag())
		}
		return []any{n, xs}
	case "filter":
		for range 3 {
			tc.startSpan(labelFromName("attempt"))
			v := ints()
			tc.stopSpan(false)
			if v%p["divisor"].(int64) != 0 {
				return v
			}
		}
		tc.abort(errAssume)
	case "permutation", "subsequence", "dict":
		values := p["values"].([]any)
		left := make([]int, len(values))
		for i := range left {
			left[i] = i
		}
		var c *collection
		if k != "permutation" {
			c = makeCollection()
		}
		chosen := []int{}
		m := object{}
		for len(left) > 0 && (c == nil || c.More()) {
			i := tc.integer(0, int64(len(left)-1), false)
			j := left[i]
			left = slices.Delete(left, int(i), int(i)+1)
			chosen = append(chosen, j)
			if k == "dict" {
				m[values[j].(string)] = flag()
			}
		}
		if k == "dict" {
			return m
		}
		if k == "subsequence" {
			slices.Sort(chosen)
		}
		xs := []any{}
		for _, i := range chosen {
			xs = append(xs, values[i])
		}
		return xs
	}
	panic("unsupported generator " + k)
}

// Keep raw choices bounded independently of the arithmetic of their map.
func projectInteger(p object, raw int64) any {
	y := new(big.Int).Mul(asBig(p["scale"]), big.NewInt(raw))
	y.Add(y, asBig(p["offset"]))
	if y.IsInt64() {
		return y.Int64()
	}
	return y
}

func projectedFloat(draw []string) float64 {
	if len(draw) != 2 || draw[0] != "f64" {
		panic("expected projected float")
	}
	word, err := strconv.ParseUint(draw[1], 16, 64)
	if err != nil {
		panic(err)
	}
	return math.Float64frombits(word)
}

// NaN must stop a comparison if reached. Earlier fields may decide first.
func productOrder(a, b any) float64 {
	if xs, ok := a.([]any); ok {
		ys := b.([]any)
		for i := 0; i < min(len(xs), len(ys)); i++ {
			if order := productOrder(xs[i], ys[i]); order != 0 {
				return order
			}
		}
		return float64(cmp.Compare(len(xs), len(ys)))
	}
	number := func(x any) *big.Float {
		switch v := x.(type) {
		case bool:
			if v {
				return big.NewFloat(1)
			}
			return big.NewFloat(0)
		case float64:
			return big.NewFloat(v)
		}
		return new(big.Float).SetInt(asBig(x))
	}
	if draw, ok := a.([]string); ok {
		x := projectedFloat(draw)
		if math.IsNaN(x) {
			return x
		}
		a = x
	}
	return float64(number(a).Cmp(number(b)))
}

func verdict(p object, draws []any) string {
	if p["even_only"] != true && p["multiple_of"] == nil && p["fail_at"] == nil {
		return "pass"
	}
	x := new(big.Int)
	if p["kind"] == "streams" {
		for _, v := range draws {
			switch v {
			case true:
				x.Add(x, big.NewInt(1))
			case false:
			default:
				x.Add(x, asBig(v))
			}
		}
	} else if p["kind"] == "counted-sum" {
		for _, v := range draws[1:] {
			x.Add(x, asBig(v))
		}
	} else if p["kind"] == "list" {
		for _, v := range draws[0].([]any) {
			x.Add(x, asBig(v))
		}
	} else {
		x = asBig(draws[0])
	}
	if p["even_only"] == true && x.Bit(0) != 0 {
		return "reject"
	}
	if m := p["multiple_of"]; m != nil && new(big.Int).Rem(x, asBig(m)).Sign() != 0 {
		return "reject"
	}
	if a := p["fail_at"]; a != nil && x.Cmp(asBig(a)) >= 0 && (p["fail_through"] == nil || x.Cmp(asBig(p["fail_through"])) <= 0) {
		return "fail"
	}
	return "pass"
}
func (tc *testCase) event(p object, phase string) object {
	counted := p["kind"] == "counted" || p["kind"] == "counted-sum"
	draws := []any{}
	err := tc.invoke(func(TestCase) {
		if p["kind"] == "streams" {
			tc.streamSteps(p, &draws)
		} else if counted {
			if p["lo"] != int64(0) {
				panic("unsupported count minimum")
			}
			DrawCounted(tc, int(p["hi"].(int64)), p["sized"] == true)
		} else if p["kind"] == "dependent" {
			loBig, hiBig := asBig(p["lo"]), asBig(p["hi"])
			if !(loBig.IsInt64() && hiBig.IsInt64()) && !(loBig.IsUint64() && hiBig.IsUint64()) {
				draw := func(lo, hi *big.Int) *big.Int {
					tc.startSpan(labelFromName("integer"))
					defer tc.stopSpan(false)
					return tc.bigInteger(lo, hi)
				}
				a, b := draw(loBig, hiBig), draw(loBig, hiBig)
				low, high := a, b
				if low.Cmp(high) > 0 {
					low, high = high, low
				}
				draws = []any{a, b, draw(low, high)}
				return
			}
			if high, ok := p["hi"].(uint64); ok {
				low := unsigned(p["lo"])
				a, b := tc.unsignedDraw(low, high), tc.unsignedDraw(low, high)
				draws = []any{a, b, tc.unsignedDraw(min(a, b), max(a, b))}
				return
			}
			lo, hi := p["lo"].(int64), p["hi"].(int64)
			a, b := tc.intDraw(lo, hi, false), tc.intDraw(lo, hi, false)
			draws = []any{a, b, tc.intDraw(min(a, b), max(a, b), true)}
		} else {
			draws = append(draws, tc.draw(p))
		}
	})
	if counted {
		draws = tc.tape()
	}
	status := "interrupted"
	if err == nil {
		status = verdict(p, draws)
	} else if err != errAssume {
		panic(err)
	}
	return object{"draws": draws, "phase": phase, "verdict": status, "choice_nodes": tc.nodes}
}
func (tc *testCase) mutate(r *stream, seen map[string]bool, emit func(*testCase) bool) {
	var groups [][]span
	for _, xs := range tc.groups {
		slices.SortFunc(xs, func(a, b span) int { return cmp.Or(cmp.Compare(a.start, b.start), cmp.Compare(a.end, b.end)) })
		if g := slices.Compact(xs); len(g) > 1 {
			groups = append(groups, g)
		}
	}
	if len(groups) == 0 {
		return
	}
	vs := tc.tape()
	for range 5 {
		group := groups[r.index(len(groups))]
		i, j := r.index(len(group)), r.index(len(group)-1)
		if j >= i {
			j++
		}
		u, v := group[min(i, j)], group[max(i, j)]
		a, b, c, d := u.start, u.end, v.start, v.end
		if a == b || c == d || !reflect.DeepEqual(tc.nodes[a].Constraints, tc.nodes[c].Constraints) {
			continue
		}
		var prefix []any
		if d <= b {
			prefix = slices.Concat(vs[:c], vs[a:])
		} else {
			src := vs[c:d]
			if r.word()>>63 != 0 {
				src = vs[a:b]
			}
			prefix = slices.Concat(vs[:a], src, vs[b:c], src, vs[d:])
		}
		if !seen[fmt.Sprintf("%#v", prefix)] && emit(newCase(r.spawn(), prefix)) {
			return
		}
	}
}
func program(p object, seed uint64, budget int) object {
	if budget < 1 {
		panic("invalid budget")
	}
	if p["kind"] == "counted-sum" {
		hi := p["hi"].(int64)
		shrinking, explicit := p["shrink"].(bool)
		unit := p["fail_at"] == int64(1) && hi >= 1 && hi <= 10 && p["even_only"] != true &&
			(p["multiple_of"] == nil || p["multiple_of"] == int64(1))
		if !explicit || p["fail_at"] == nil || asBig(p["fail_at"]).Sign() < 0 ||
			(shrinking && !unit && (p["fail_at"] != int64(0) || hi < 0 || hi > 65 || (budget == 1 && hi > 10))) ||
			(!shrinking && (budget > 24 || hi < 1 || hi > 10)) ||
			(p["fail_through"] != nil && asBig(p["fail_through"]).Cmp(asBig(p["fail_at"])) < 0) ||
			(p["multiple_of"] != nil && asBig(p["multiple_of"]).Sign() < 1) {
			panic("unsupported counted total generation")
		}
	}
	r := seeded(seed)
	valid, invalid := 0, 0
	seen := map[string]bool{}
	trace := []object{}
	var failing *testCase
	result := object{"status": "pass"}
	done := false
	emit := func(tc *testCase) bool {
		e := tc.event(p, "generate")
		trace = append(trace, e)
		seen[fmt.Sprintf("%#v", tc.tape())] = true
		switch e["verdict"] {
		case "pass":
			valid++
		case "fail":
			failing = tc
			result = object{"status": "fail", "draws": e["draws"]}
			done = true
		default:
			invalid++
			if valid < 10 && invalid >= 50 && p["suppress_filter"] != true {
				result = object{"status": "health_check", "check": "filter_too_much"}
				done = true
			} else if invalid > 458+100*valid {
				if valid == 0 {
					result = object{"status": "unsatisfiable"}
				}
				done = true
			}
		}
		done = done || valid >= budget || len(tc.nodes) == 0
		return done
	}
	if budget > 1 {
		emit(newCase(nil, nil))
	}
	for !done {
		tc := newCase(r.spawn(), nil)
		if !emit(tc) && valid >= 10 && trace[len(trace)-1]["verdict"] == "pass" {
			tc.mutate(r, seen, emit)
		}
	}
	if result["status"] == "fail" {
		if p["kind"] == "counted" || (p["kind"] == "counted-sum" && p["shrink"] == true) {
			trace, result = shrinkCounted(p, trace, r)
		} else if p["kind"] == "streams" && p["shrink"] == true {
			trace, result = shrinkStream(p, trace, failing, r)
		} else if p["kind"] == "counted-sum" || p["kind"] == "streams" {
			trace, result = confirmFailure(p, trace, failing.tape())
		} else {
			trace, result = shrink(p, trace, r)
		}
	}
	return object{"trace": trace, "result": result}
}

// Without shrinking, confirm the generated tape four times before the final callback.
func confirmFailure(p object, trace []object, tape []any) ([]object, object) {
	encoded, err := blob(tape)
	if err != nil {
		panic(err)
	}
	for i := 0; i < 5; i++ {
		phase := "unreported"
		if i == 4 {
			phase = "final"
		}
		tc := newCase(nil, tape)
		e := tc.event(p, phase)
		if !tc.matches(tape) || e["verdict"] != "fail" {
			panic(errDidNotReproduce)
		}
		if phase == "unreported" {
			e["choice_nodes"] = nil
		}
		trace = append(trace, e)
	}
	return trace, object{"status": "fail", "draws": trace[len(trace)-1]["draws"], "blob": encoded}
}
