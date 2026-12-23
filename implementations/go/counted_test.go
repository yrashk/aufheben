package hegel

import (
	"errors"
	"slices"
	"testing"
)

func TestCountedPublic(t *testing.T) {
	for minimum, want := range map[int]int{0: 33, 1: 368, 2: 380, 3: 390, 7: 81, 10: 103} {
		calls := 0
		var last []int
		body := func(tc TestCase) {
			calls++
			last = DrawCounted(tc, 10, true)
			tc.Assume(len(last)%max(1, minimum) == 0)
			if len(last) >= minimum {
				tc.Fail()
			}
		}
		err := Run(body, WithSeed(42), WithTestCases(32))
		if !errors.Is(err, errPropTestFailed) || calls != want || !slices.Equal(last, make([]int, minimum)) {
			t.Fatalf("minimum %d: %v after %d calls: %v", minimum, err, calls, last)
		}
		encoded, err := blob(countTape(countZeros(minimum)))
		if err != nil {
			t.Fatal(err)
		}
		if err := Run(body, WithReplay(encoded)); !errors.Is(err, errPropTestFailed) || calls != want+1 {
			t.Fatalf("failure replay: %v", err)
		}
		if err := Run(func(tc TestCase) { DrawCounted(tc, 10, true) }, WithReplay(encoded)); !errors.Is(err, errDidNotReproduce) {
			t.Fatalf("changed predicate: %v", err)
		}
	}
}

// A six in the suffix shares the count's duplicate group. Reprocessing
// that group before the fours adds an extra, rejected count-three probe.
func TestCountGroupOrder(t *testing.T) {
	p := object{"kind": "counted", "lo": int64(0), "hi": int64(6), "fail_at": int64(6)}
	trace := program(p, 2634055118910479523, 8)["trace"].([]object)
	if len(trace) != 112 {
		t.Fatalf("got %d callbacks", len(trace))
	}
	e := trace[41]
	if e["accepted"] != true || !slices.Equal(countValues(e["draws"].([]any)), []int{6, 0, 6, 0, 0, 0, 0}) {
		t.Fatalf("unexpected probe: %v", e)
	}
}

func TestReplayCountedSum(t *testing.T) {
	p := object{"kind": "counted-sum", "lo": int64(0), "hi": int64(66), "sized": true, "multiple_of": int64(17), "fail_at": int64(34)}
	tape, err := choices("AXicY2EAAi5GIMEEoRghlCKEcgIABPcAlw==")
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{"fail", "pass", "reject"} {
		e := newCase(nil, tape).event(p, "final")
		if e["verdict"] != want || len(e["draws"].([]any)) != 3 {
			t.Fatalf("wanted %s on [2, 1, 33], got %v", want, e)
		}
		if want == "fail" {
			p["fail_at"] = int64(35)
		} else {
			p["multiple_of"] = int64(3)
		}
	}
}

func TestGenerateCountedSum(t *testing.T) {
	p := object{"kind": "counted-sum", "lo": int64(0), "hi": int64(10), "fail_at": int64(13), "shrink": false}
	r := program(p, 275, 1)
	trace := r["trace"].([]object)
	if len(trace) != 6 || trace[5]["phase"] != "final" || r["result"].(object)["blob"] != "AXicY2EAAi5GIMEModhReMwABDgAQQ==" {
		t.Fatal(r)
	}
	for _, e := range trace[1:5] {
		if e["phase"] != "unreported" || e["choice_nodes"] != nil {
			t.Fatal(e)
		}
	}
	p["sized"] = true
	if program(p, 275, 1)["result"].(object)["status"] != "pass" {
		t.Fatal("shared packet exceeded its limit")
	}
}

func TestShrinkCountedTotalToEmpty(t *testing.T) {
	p := object{"kind": "counted-sum", "lo": int64(0), "hi": int64(10), "fail_at": int64(0), "shrink": true}
	r := program(p, 275, 1)
	probe := r["trace"].([]object)[6]
	if probe["accepted"] != false || len(probe["draws"].([]any)) != 1 || r["result"].(object)["blob"] != "AAEAAAAACgEAAAAA" {
		t.Fatal(r)
	}
}

func TestCountedUnit(t *testing.T) {
	p := object{"kind": "counted-sum", "lo": int64(0), "hi": int64(10), "fail_at": int64(1), "shrink": true}
	r := program(p, 38, 1)
	trace := r["trace"].([]object)
	if trace[7]["accepted"] != true || trace[8]["verdict"] != "pass" || r["result"].(object)["blob"] != "AXicY2IAAi5GIMEIpQABDgAb" {
		t.Fatal(r)
	}
}

func TestLowerCountedUnit(t *testing.T) {
	p := object{"kind": "counted-sum", "lo": int64(0), "hi": int64(10), "fail_at": int64(1), "shrink": true}
	r := program(p, 275, 1)
	trace := r["trace"].([]object)
	if trace[9]["verdict"] != "interrupted" || trace[10]["verdict"] != "interrupted" || trace[11]["accepted"] != true || r["result"].(object)["blob"] != "AXicY2IAAi5GIMEIpQABDgAb" {
		t.Fatal(r)
	}
}
