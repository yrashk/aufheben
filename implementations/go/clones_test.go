package hegel

import (
	"errors"
	"testing"
)

// Pinned Python oracle, seed 100, budget one. The outer and inner
// records are distinct even though both draws use the same bounds.
func TestCloneCallback(t *testing.T) {
	const encoded = "AXicY2RgYGBlBhIMXIxAgpORkZURzvsPAAQNATA="
	calls := 0
	body := func(tc TestCase) {
		calls++
		child := Clone(tc)
		a := Draw(child, Integers(-10, 10))
		flag := Draw(child, Booleans())
		b := Draw(Clone(child), Integers(-10, 10))
		if a != 9 || !flag || b != -1 {
			t.Fatalf("unexpected child draws %d %v %d", a, flag, b)
		}
		tc.Fail()
	}
	if err := Run(body, WithSeed(100), WithTestCases(1)); !errors.Is(err, errPropTestFailed) || calls != 6 {
		t.Fatalf("generation: %v, %d calls", err, calls)
	}
	if err := Run(body, WithReplay(encoded)); !errors.Is(err, errPropTestFailed) || calls != 7 {
		t.Fatalf("replay: %v, %d calls", err, calls)
	}
	for _, other := range []testBody{
		func(tc TestCase) { Draw(Clone(tc), Integers(-10, 10)); tc.Fail() },
		func(tc TestCase) { Draw(tc, Integers(-10, 10)); tc.Fail() },
		func(tc TestCase) { Draw(Clone(tc), Booleans()); tc.Fail() },
	} {
		if err := Run(other, WithReplay(encoded)); !errors.Is(err, errDidNotReproduce) {
			t.Fatalf("accepted changed structure: %v", err)
		}
	}
}

func TestCloneEntropyIsolation(t *testing.T) {
	for seed := range uint64(64) {
		run := func(extra bool) (int, int) {
			root := newCase(seeded(seed).spawn(), nil)
			a, b := Clone(root), Clone(root)
			g := Integers(-1024, 1024)
			x := Draw(a, g)
			if extra {
				Clone(Clone(b))
			}
			return x, Draw(a, g)
		}
		x, y := run(false)
		if a, b := run(true); x != a || y != b {
			t.Fatal("sibling consumed entropy", seed)
		}
	}
}
