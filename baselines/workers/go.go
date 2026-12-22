// External consumer of the original Go frontend. Build outside its source tree.
package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	h "hegel.dev/go/hegel"
	"os"
	"runtime"
	"strconv"
	"strings"
)

type program struct {
	Kind             string
	Lo, Hi           json.Number
	Minimum, Maximum int
	P                float64
	Scale, Offset    int64
	Fail             *int64 `json:"fail_at"`
	Through          *int64 `json:"fail_through"`
	Even             bool   `json:"even_only"`
	Multiple         int64  `json:"multiple_of"`
	Suppress         bool   `json:"suppress_filter"`
}
type request struct {
	Program program
	Seed    uint64
	Budget  int
	Blob    string
}
type object = map[string]any

func run(req request) (response object) {
	defer func() {
		if x := recover(); x != nil {
			response = object{"error": fmt.Sprint(x)}
		}
	}()
	p := req.Program
	events := []object{}
	opts := []h.Option{h.WithTestCases(req.Budget), h.WithDatabase(""), h.WithSeed(int64(req.Seed)), h.WithDerandomize(false), h.WithReportMultipleFailures(false), h.WithPhases(h.PhaseGenerate, h.PhaseShrink), h.WithReproductionBlob(false), h.WithVerbosity(h.VerbosityQuiet), h.WithReplay(req.Blob)}
	if p.Suppress {
		opts = append(opts, h.SuppressHealthCheck(h.FilterTooMuch))
	}
	err := h.Run(func(tc h.TestCase) {
		event := object{"draws": []any{}, "verdict": "interrupted"}
		events = append(events, event)
		var draws []any
		var x int64
		var lo, hi int64
		if p.Kind != "boolean" && p.Kind != "weighted" {
			var err error
			hi, err = p.Hi.Int64()
			if err != nil && p.Kind == "integer" {
				minVal, e1 := strconv.ParseUint(p.Lo.String(), 10, 64)
				maxVal, e2 := strconv.ParseUint(p.Hi.String(), 10, 64)
				if e1 != nil || e2 != nil {
					panic("invalid unsigned range")
				}
				event["draws"], event["verdict"] = []any{h.Draw(tc, h.Integers(minVal, maxVal))}, "pass"
				return
			}
			if err != nil {
				panic(err)
			}
			lo, err = p.Lo.Int64()
			if err != nil {
				panic(err)
			}
		}
		ints := h.Integers(lo, hi)
		switch p.Kind {
		case "boolean":
			draws = []any{h.Draw(tc, h.Booleans())}
		case "weighted":
			draws = []any{h.Draw(tc, h.WeightedBooleans(p.P))}
		case "integer":
			x = h.Draw(tc, ints)
			draws = []any{x}
		case "affine":
			x = h.Draw(tc, h.Map(ints, func(n int64) int64 { return n*p.Scale + p.Offset }))
			draws = []any{x}
		case "dependent":
			a, b := h.Draw(tc, ints), h.Draw(tc, ints)
			draws = []any{a, b, h.Draw(tc, h.Integers(min(a, b), max(a, b)))}
		case "list":
			xs := h.Draw(tc, h.Lists(ints).MinSize(p.Minimum).MaxSize(p.Maximum))
			if xs == nil {
				xs = []int64{}
			}
			for _, n := range xs {
				x += n
			}
			draws = []any{xs}
		default:
			panic("unsupported")
		}
		event["draws"], event["verdict"] = draws, "pass"
		if p.Even && x%2 != 0 || p.Multiple != 0 && x%p.Multiple != 0 {
			event["verdict"] = "reject"
			tc.Assume(false)
		}
		if p.Fail != nil && x >= *p.Fail && (p.Through == nil || x <= *p.Through) {
			event["verdict"] = "fail"
			tc.Fail()
		}
	}, opts...)
	status := "pass"
	if err != nil {
		msg := strings.ToLower(err.Error())
		switch {
		case strings.HasPrefix(msg, "property test failed"):
			status = "fail"
		case strings.Contains(msg, "filter_too_much") || strings.Contains(msg, "filtertoomuch"):
			status = "health_check"
		case strings.Contains(msg, "unsatisfiable"):
			status = "unsatisfiable"
		default:
			return object{"error": err.Error()}
		}
	}
	return object{"trace": events, "status": status}
}
func main() {
	out := json.NewEncoder(os.Stdout)
	os.Stdout = os.Stderr
	out.Encode(object{"runtime": runtime.Version()})
	lines := bufio.NewScanner(os.Stdin)
	for lines.Scan() {
		var req request
		if err := json.Unmarshal(lines.Bytes(), &req); err != nil {
			out.Encode(object{"error": err.Error()})
			continue
		}
		out.Encode(run(req))
	}
}
