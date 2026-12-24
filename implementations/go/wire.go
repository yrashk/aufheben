package hegel

import (
	"bytes"
	"encoding/json"
	"fmt"
	"math"
	"math/big"
	"strconv"
	"strings"
)

// Keep integer lexemes away from float64. The oracle reserves arrays for
// magnitudes at or beyond 2^63, including the most negative signed value.
func decode(v any) any {
	switch x := v.(type) {
	case json.Number:
		if i, e := x.Int64(); e == nil {
			return i
		}
		f, e := x.Float64()
		if e != nil {
			panic(e)
		}
		return f
	case object:
		for k, a := range x {
			x[k] = decode(a)
		}
	case []any:
		if len(x) == 2 && x[0] == "integer" {
			s := x[1].(string)
			if s == "-9223372036854775808" {
				return int64(math.MinInt64)
			}
			if large, ok := new(big.Int).SetString(s, 10); ok && !large.IsInt64() && !large.IsUint64() && large.String() == s {
				return large
			}
			n, e := strconv.ParseUint(s, 10, 64)
			if e != nil || n <= math.MaxInt64 || strconv.FormatUint(n, 10) != s {
				panic("invalid integer tag")
			}
			return n
		}
		for i, a := range x {
			x[i] = decode(a)
		}
	}
	return v
}
func wire(v any) any {
	switch x := v.(type) {
	case *big.Int:
		if x.IsInt64() {
			return wire(x.Int64())
		}
		return []string{"integer", x.String()}
	case int64:
		if x == math.MinInt64 {
			return []string{"integer", strconv.FormatInt(x, 10)}
		}
	case uint64:
		if x > math.MaxInt64 {
			return []string{"integer", strconv.FormatUint(x, 10)}
		}
	case float64:
		s := strconv.FormatFloat(x, 'g', -1, 64)
		if !strings.ContainsAny(s, ".eE") {
			s += ".0"
		}
		return json.Number(s)
	case object:
		out := object{}
		for k, a := range x {
			out[k] = wire(a)
		}
		return out
	case []any:
		out := make([]any, len(x))
		for i, a := range x {
			out[i] = wire(a)
		}
		return out
	case []object:
		out := make([]any, len(x))
		for i, a := range x {
			out[i] = wire(a)
		}
		return out
	case []node:
		if x == nil {
			return nil
		}
		out := make([]object, len(x))
		for i, a := range x {
			out[i] = object{"type": a.Kind, "value": wire(a.Value), "constraints": wire(a.Constraints), "was_forced": a.Forced}
		}
		return out
	}
	return v
}
func parse(data []byte) object {
	d := json.NewDecoder(bytes.NewReader(data))
	d.UseNumber()
	var req object
	if err := d.Decode(&req); err != nil {
		panic(err)
	}
	return decode(req).(object)
}
func unsigned(v any) uint64 {
	if x, ok := v.(int64); ok && x >= 0 {
		return uint64(x)
	}
	return v.(uint64)
}

// ExecuteProgram handles a single portable conformance request.
func ExecuteProgram(line []byte) (out []byte) {
	defer func() {
		if err := recover(); err != nil {
			out, _ = json.Marshal(object{"error": fmt.Sprint(err)})
		}
	}()
	req := parse(line)
	p := req["program"].(object)
	var result object
	switch req["op"] {
	case nil, "run":
		result = program(p, unsigned(req["seed"]), int(req["budget"].(int64)))
	case "replay":
		if p["kind"] == "counted" || p["kind"] == "counted-sum" || p["kind"] == "streams" {
			tape, err := choices(req["blob"].(string))
			if err != nil {
				panic(err)
			}
			tc := newCase(nil, tape)
			event := tc.event(p, "final")
			passing := p["fail_at"] != nil && event["verdict"] == "pass"
			if (event["verdict"] != "fail" && !passing) || !tc.matchesReplay(tape) {
				panic(errDidNotReproduce)
			}
			encoded, err := blob(tc.tape())
			if err != nil {
				panic(err)
			}
			result = object{"event": event, "blob": encoded}
			break
		}
		// Unconditional probes fail immediately after a complete draw.
		product := p["kind"] == "tuple"
		floating := p["kind"] == "float"
		alwaysFail := (product && p["fail_at"] == nil) || p["kind"] == "tree" ||
			p["kind"] == "ipv4" || p["kind"] == "ipv6" || p["kind"] == "uuid" ||
			p["kind"] == "binary" || p["kind"] == "text" || p["kind"] == "characters" || (floating && p["fail_at"] == nil)
		if !alwaysFail && !floating && !product && p["kind"] != "list" && p["kind"] != "integer" && p["kind"] != "affine" {
			panic("unsupported replay")
		}
		tape, e := choices(req["blob"].(string))
		if e != nil {
			panic(e)
		}
		tc := newCase(nil, tape)
		var draw any
		status := "fail"
		err := tc.invoke(func(TestCase) {
			draw = tc.draw(p)
			if floating && !alwaysFail {
				word, err := strconv.ParseUint(draw.([]string)[1], 16, 64)
				if err != nil {
					panic(err)
				}
				x := math.Float64frombits(word)
				if !(floatValue(p["fail_at"], 0) <= x && x <= floatValue(p["fail_through"], x)) {
					status = "pass"
				}
			} else if product && !alwaysFail {
				if productOrder(draw, p["fail_at"]) < 0 ||
					(p["fail_through"] != nil && productOrder(draw, p["fail_through"]) > 0) {
					status = "pass"
				}
			} else if !alwaysFail {
				status = verdict(p, []any{draw})
			}
			if status == "fail" {
				tc.Fail()
			}
		})
		passingReplay := err == nil && (floating || product || p["kind"] == "list" || p["kind"] == "integer" || p["kind"] == "affine") && p["fail_at"] != nil && status == "pass"
		if (!failed(err) && !passingReplay) || !tc.matchesReplay(tape) {
			panic(errDidNotReproduce)
		}
		encoded, e := blob(tc.tape())
		if e != nil {
			panic(e)
		}
		result = object{"event": object{"draws": []any{draw}, "phase": "final", "verdict": status, "choice_nodes": tc.nodes}, "blob": encoded}
	default:
		panic("unsupported operation")
	}
	out, err := json.Marshal(wire(result))
	if err != nil {
		panic(err)
	}
	return out
}
