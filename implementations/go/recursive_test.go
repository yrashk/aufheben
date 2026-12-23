package hegel

import (
	"reflect"
	"strings"
	"testing"
)

type recursiveNode struct {
	value       int
	left, right *recursiveNode
}

func recursiveTree() RecursiveGenerator[*recursiveNode] {
	leaf := Map(Integers(0, 100), func(value int) *recursiveNode {
		return &recursiveNode{value: value}
	})
	return Recursive(leaf, func(subtree Generator[*recursiveNode]) Generator[*recursiveNode] {
		return Composite(func(tc TestCase) *recursiveNode {
			return &recursiveNode{
				left:  Draw(tc, subtree),
				right: Draw(tc, subtree),
			}
		})
	})
}

func treeDimensions(n *recursiveNode) (depth, leaves int) {
	if n.left == nil && n.right == nil {
		return 0, 1
	}
	leftDepth, leftLeaves := treeDimensions(n.left)
	rightDepth, rightLeaves := treeDimensions(n.right)
	return max(leftDepth, rightDepth) + 1, leftLeaves + rightLeaves
}

func TestRecursiveGeneratesBoundedTrees(t *testing.T) {
	t.Parallel()
	const (
		maxDepth  = 4
		maxLeaves = 8
	)
	gen := recursiveTree().MaxDepth(maxDepth).MaxLeaves(maxLeaves)
	var sawBranch bool

	Test(t, func(ht *T) {
		tree := Draw(ht, gen)
		depth, leaves := treeDimensions(tree)
		if depth > maxDepth {
			ht.Fatalf("tree depth %d exceeds maximum %d", depth, maxDepth)
		}
		if leaves > maxLeaves {
			ht.Fatalf("tree has %d leaves, exceeds maximum %d", leaves, maxLeaves)
		}
		if depth > 0 {
			sawBranch = true
		}
	}, WithTestCases(100))
	if !sawBranch {
		t.Fatal("recursive generator never generated a branch")
	}
}

func TestRecursiveMaxDepthZeroOnlyGeneratesLeaves(t *testing.T) {
	t.Parallel()
	branchCalls := 0
	gen := Recursive(Just(42), func(Generator[int]) Generator[int] {
		branchCalls++
		return Just(0)
	}).MaxDepth(0)

	Test(t, func(ht *T) {
		if got := Draw(ht, gen); got != 42 {
			ht.Fatalf("got %d, want leaf value 42", got)
		}
	}, WithTestCases(20))
	if branchCalls != 0 {
		t.Fatalf("branch called %d times at maximum depth zero", branchCalls)
	}
}

func TestRecursiveBuilderMethodsAreImmutable(t *testing.T) {
	t.Parallel()
	base := Recursive(Just(0), func(Generator[int]) Generator[int] { return Just(1) })
	configured := base.MaxDepth(7).MaxLeaves(11)

	if base.maxDepth != defaultRecursiveMaxDepth || base.maxLeaves != defaultRecursiveMaxLeaves {
		t.Fatalf("configuration mutated base: depth=%d leaves=%d", base.maxDepth, base.maxLeaves)
	}
	if configured.maxDepth != 7 || configured.maxLeaves != 11 {
		t.Fatalf("configuration not applied: depth=%d leaves=%d", configured.maxDepth, configured.maxLeaves)
	}
}

func TestRecursiveRejectsNegativeLimits(t *testing.T) {
	t.Parallel()
	base := Recursive(Just(0), func(Generator[int]) Generator[int] { return Just(1) })
	for _, test := range []struct {
		name string
		gen  RecursiveGenerator[int]
		want string
	}{
		{name: "depth", gen: base.MaxDepth(-1), want: "max_depth=-1 must be non-negative"},
		{name: "leaves", gen: base.MaxLeaves(-1), want: "max_leaves=-1 must be non-negative"},
	} {
		t.Run(test.name, func(t *testing.T) {
			_, err := test.gen.draw(&testCase{})
			if err == nil || !strings.Contains(err.Error(), test.want) {
				t.Fatalf("draw error = %v, want %q", err, test.want)
			}
		})
	}
}

func TestRecursiveWorkerReplayAfterRetry(t *testing.T) {
	// Rust seed 15998078693349660331. The first leaf (-2) is discarded
	// after the finish decision requests a second attempt.
	const tape = "AXic42ZgYGBkZOBiBNLsQALM+McIAlAOM4zBwMgAACD9AUo="
	run := func(encoded string) object {
		return parse(ExecuteProgram([]byte(`{"op":"replay","program":{"kind":"tree","depth":2,"leaves":11,"lo":-3,"hi":3},"blob":"` + encoded + `"}`)))
	}
	out := run(tape)
	event, ok := out["event"].(object)
	if !ok || event["verdict"] != "fail" || event["phase"] != "final" ||
		!reflect.DeepEqual(event["draws"], []any{[]any{int64(3), int64(0)}}) {
		t.Fatalf("expected the second tree, got %v", out)
	}
	want := []any{true, int64(7), false, int64(-2), true, true, false, int64(3), false, int64(0), false}
	got, err := choices(out["blob"].(string))
	if err != nil || !reflect.DeepEqual(got, want) {
		t.Fatalf("replayed choices = %v, err = %v", got, err)
	}
	short, err := blob(want[:len(want)-1])
	if err != nil {
		t.Fatal(err)
	}
	if run(short)["error"] == nil {
		t.Fatal("accepted a tree missing the finish marker")
	}
}

func TestRecursiveForcedStopReplay(t *testing.T) {
	// Both forced positions ignore stale kinds. The final position may
	// also be absent after two completed retries.
	want := []any{false, int64(1), true, false, int64(2), true, false, int64(3), false}
	for _, suffix := range [][]any{nil, {true}, {int64(2)}} {
		tape := append([]any{int64(1)}, want[1:8]...)
		encoded, err := blob(append(tape, suffix...))
		if err != nil {
			t.Fatal(err)
		}
		out := parse(ExecuteProgram([]byte(`{"op":"replay","program":{"kind":"tree","depth":0,"leaves":1,"lo":1,"hi":3},"blob":"` + encoded + `"}`)))
		saved, ok := out["blob"].(string)
		if !ok {
			t.Fatalf("failed to replay forced stop: %v", out)
		}
		got, err := choices(saved)
		if err != nil || !reflect.DeepEqual(got, want) {
			t.Fatalf("replayed choices = %v, err = %v", got, err)
		}
	}
}
