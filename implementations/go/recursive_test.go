package hegel

import (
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
