package hegel

import (
	"encoding/json"
	"fmt"
	"io/fs"
	"math"
	"math/big"
	"os"
	"path/filepath"
	"reflect"
	"testing"
)

// Compare the wire output after parsing numeric lexemes losslessly, so
// integer, boolean and floating point representations stay distinct.
func checkOutput(t *testing.T, where string, out object, want object) {
	t.Helper()
	data, err := json.Marshal(wire(out))
	if err != nil {
		t.Fatal(err)
	}
	got := parse(data)
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("%s: wire mismatch: %.900s", where, data)
	}
}
func TestPortableCorpus(t *testing.T) {
	var matched, calls, blobs int
	err := filepath.WalkDir("../../fixtures", func(path string, d fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if d.IsDir() || filepath.Ext(path) != ".json" {
			return nil
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		corpus := parse(data)
		runs := corpus["runs"].([]any)
		if len(runs) == 0 || corpus["schema"] != int64(2) && corpus["schema"] != "oracle-values-1" {
			t.Fatalf("bad corpus %s", path)
		}
		for i, raw := range runs {
			run := raw.(object)
			p := run["program"].(object)
			budget, ok := run["budget"].(int64)
			if !ok {
				budget = corpus["settings"].(object)["test_cases"].(int64)
			}
			out := program(p, unsigned(run["seed"]), int(budget))
			where := fmt.Sprintf("%s run %d", path, i)
			expected := run["trace"].([]any)
			events := out["trace"].([]object)
			if len(events) != len(expected) {
				t.Fatalf("%s: %d calls, expected %d", where, len(events), len(expected))
			}
			for j, e := range events {
				checkOutput(t, fmt.Sprintf("%s call %d", where, j), e, expected[j].(object))
			}
			result := run["result"].(object)
			checkOutput(t, where, out["result"].(object), result)
			if result["status"] == "fail" {
				encoded := result["blob"].(string)
				tape, err := choices(encoded)
				if err != nil {
					t.Fatal(err)
				}
				tc := newCase(nil, tape)
				final := tc.event(p, "final")
				if !tc.matches(tape) || final["verdict"] != "fail" {
					t.Fatal(where, "invalid replay")
				}
				checkOutput(t, where, final, expected[len(expected)-1].(object))
				if s, e := blob(tc.tape()); e != nil || s != encoded {
					t.Fatal(where, "blob drift")
				}
				blobs++
			}
			matched++
			calls += len(events)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	if matched == 0 || blobs == 0 {
		t.Fatal("empty coverage")
	}
	t.Logf("%d runs, %d calls, %d actual failure replays", matched, calls, blobs)
}

func TestGeneratedReplayRoundTrip(t *testing.T) {
	Test(t, func(tc *T) {
		a := Draw(tc, Integers[int64](math.MinInt64, math.MaxInt64))
		b := Draw(tc, Booleans())
		tape := []any{a, b}
		encoded, err := blob(tape)
		if err != nil {
			tc.Fatal(err)
		}
		xs, err := choices(encoded)
		if err != nil || !reflect.DeepEqual(tape, xs) {
			tc.Fatal("changed choice type or value")
		}
	}, WithTestCases(1000), WithSeed(88))
	for _, bad := range []string{"", "AAIAAAA=", "AAIAAAABAf8B", "not a blob"} {
		if _, err := choices(bad); err == nil {
			t.Fatalf("accepted %q", bad)
		}
	}
}

func TestDependentUnsigned(t *testing.T) {
	const a uint64 = 1 << 63
	p := object{"kind": "dependent", "lo": a, "hi": a + 1}
	for budget, want := range map[int][]any{1: {a + 1, a + 1, a + 1}, 11: {a, a + 1, a + 1}} {
		trace := program(p, 8783901038519388651, budget)["trace"].([]object)
		if got := trace[budget-1]["draws"]; !reflect.DeepEqual(got, want) {
			t.Fatalf("budget %d got %v want %v", budget, got, want)
		}
	}
}

func TestFixedPairTape(t *testing.T) {
	p := object{"kind": "list", "lo": int64(0), "hi": int64(31), "minimum": int64(2), "maximum": int64(2), "fail_at": int64(62)}
	r := program(p, 5877597224025530516, 33)
	trace := r["trace"].([]object)
	if len(trace) != 70 || r["result"].(object)["blob"] != "AXicY2IAAi5GICEPpQACHABX" {
		t.Fatalf("unexpected pair trace: %d calls, result %v", len(trace), r["result"])
	}
	for _, n := range trace[22]["choice_nodes"].([]node) {
		if n.Kind != "integer" || n.Value != int64(0) {
			t.Fatalf("unexpected choice %v", n)
		}
	}
}

func TestRequiredMarkerDeletions(t *testing.T) {
	for _, threshold := range []int64{1, 2} {
		p := object{"kind": "list", "lo": int64(0), "hi": int64(2), "minimum": int64(3), "maximum": int64(4), "fail_at": threshold}
		out := program(p, 1451875, 1)
		trace := out["trace"].([]object)
		for _, e := range trace[36:39] {
			if e["verdict"] != "interrupted" || e["accepted"] != false {
				t.Fatal(e)
			}
			var vs []any
			for _, n := range e["choice_nodes"].([]node) {
				vs = append(vs, n.Value)
			}
			if !reflect.DeepEqual(vs, []any{true, int64(0), true, int64(2), true}) {
				t.Fatalf("%#v", vs)
			}
		}
	}
}

func TestListPassOrderAfterDeletion(t *testing.T) {
	p := object{"kind": "list", "lo": int64(0), "hi": int64(3), "minimum": int64(3), "maximum": int64(5), "fail_at": int64(9)}
	trace := program(p, 1451900, 3)["trace"].([]object)
	if len(trace) != 198 || trace[130]["accepted"] != true {
		t.Fatalf("unexpected shrink history with %d calls", len(trace))
	}
	for j, want := range [][]int64{{3, 0, 3}, {3, 1, 3}, {3, 3, 0}, {3, 3, 1}, {3, 3, 2}, {1, 1, 1}} {
		choices := trace[131+j]["choice_nodes"].([]node)
		for i, v := range want {
			if choices[2*i+1].Value != v {
				t.Fatalf("callback %d got %v want %v", 131+j, choices, want)
			}
		}
	}
}

func TestTranslatedDependent(t *testing.T) {
	var previous [][]string
	for _, bits := range []int{200, 500, 1153} {
		lo := power(bits)
		hi := new(big.Int).Add(lo, big.NewInt(256))
		p := object{"kind": "dependent", "lo": lo, "hi": hi}
		trace := program(p, 688, 31)["trace"].([]object)
		var got [][]string
		for _, event := range trace {
			row := []string{}
			for _, x := range event["draws"].([]any) {
				row = append(row, new(big.Int).Sub(asBig(x), lo).String())
			}
			if len(row) != 3 {
				t.Fatalf("expected three draws, got %v", row)
			}
			got = append(got, row)
		}
		if previous != nil && !reflect.DeepEqual(previous, got) {
			t.Fatalf("offsets changed at %d bits", bits)
		}
		previous = got
	}
}
