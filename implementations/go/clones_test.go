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
	for _, shorter := range []testBody{
		func(tc TestCase) { Clone(tc); tc.Fail() },
		func(tc TestCase) {
			if Draw(Clone(tc), Integers(-10, 10)) != 9 {
				t.Fatal("wrong prefix")
			}
			tc.Fail()
		},
		func(tc TestCase) {
			child := Clone(tc)
			Draw(child, Integers(-10, 10))
			Draw(child, Booleans())
			Clone(child)
			tc.Fail()
		},
	} {
		if err := Run(shorter, WithReplay(encoded)); !errors.Is(err, errPropTestFailed) {
			t.Fatalf("valid child prefix: %v", err)
		}
	}
	for _, other := range []testBody{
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

func TestNestedIntegerReduction(t *testing.T) {
	const encoded = "AXicY2RgYGBlhBEMXCCSEQABGAAa"
	var calls, completed, last int
	body := func(tc TestCase) {
		calls++
		leaf := Clone(Clone(tc))
		last = Draw(leaf, Integers(0, 10))
		completed++
		if last >= 1 {
			tc.Fail()
		}
	}
	err := Run(body, WithSeed(100), WithTestCases(10))
	if !errors.Is(err, errPropTestFailed) || calls != 111 || calls-completed != 96 || last != 1 {
		t.Fatalf("got %v, %d calls, %d complete, last %d", err, calls, completed, last)
	}
	if err := Run(body, WithReplay(encoded)); !errors.Is(err, errPropTestFailed) || last != 1 || calls != 112 {
		t.Fatalf("replay %v", err)
	}
	if err := Run(func(tc TestCase) {
		x := Draw(Clone(Clone(tc)), Integers(0, 10))
		if x > 1 {
			tc.Fail()
		}
	}, WithReplay(encoded)); !errors.Is(err, errDidNotReproduce) {
		t.Fatalf("changed predicate %v", err)
	}
}

// The candidate distance fits int64 but adding the origin does not.
// Confirming this failure used to silently redraw the low endpoint.
func TestCloneUnsignedSeam(t *testing.T) {
	const lo uint64 = 1 << 63
	const seed uint64 = 10315424430853489748
	const encoded = "AAEAAAAFAQAAAAAKCQAAAAEAAAAAAACAAA=="
	var calls int
	var last uint64
	body := func(tc TestCase) {
		calls++
		last = Draw(Clone(tc), Integers(lo, lo+2))
		if last == lo+1 {
			tc.Fail()
		}
	}
	options := applyOpts([]Option{WithTestCases(3)})
	options.seed = seed
	if err := runNative(body, options); !errors.Is(err, errPropTestFailed) || calls != 21 || last != lo+1 {
		t.Fatalf("got %v, calls=%d last=%d", err, calls, last)
	}
	if err := Run(body, WithReplay(encoded)); !errors.Is(err, errPropTestFailed) || calls != 22 || last != lo+1 {
		t.Fatalf("replay: %v", err)
	}
}

func TestSiblingReductionInBothOrders(t *testing.T) {
	const encoded = "AXicY2JgYGBlBBIMXCCSGYnNAgACWwAs"
	for first := range 2 {
		calls, complete := 0, 0
		var last [2]int
		body := func(tc TestCase) {
			calls++
			children := [2]TestCase{Clone(tc), Clone(tc)}
			g := Integers(0, 10)
			last[first] = Draw(children[first], g)
			last[1-first] = Draw(children[1-first], g)
			complete++
			if last[0]+last[1] >= 7 {
				tc.Fail()
			}
		}
		err := Run(body, WithSeed(100), WithTestCases(10))
		if !errors.Is(err, errPropTestFailed) || calls != 98 || calls-complete != 71 || last != [2]int{3, 4} {
			t.Fatalf("first %d, got %v, %d calls, %d complete, last %v", first, err, calls, complete, last)
		}
		if err := Run(body, WithReplay(encoded)); !errors.Is(err, errPropTestFailed) || calls != 99 || last != [2]int{3, 4} {
			t.Fatalf("replay: %v", err)
		}
		if err := Run(func(tc TestCase) {
			left, right := Clone(tc), Clone(tc)
			if Draw(left, Integers(0, 10))+Draw(right, Integers(0, 10)) > 7 {
				tc.Fail()
			}
		}, WithReplay(encoded)); !errors.Is(err, errDidNotReproduce) {
			t.Fatalf("changed predicate: %v", err)
		}
	}
}

func TestClonePairReduction(t *testing.T) {
	for _, c := range []struct {
		depth, hi, second, threshold int
		want                         [2]int
		calls, interrupted           int
		encoded                      string
	}{
		{2, 10, 10, 7, [2]int{0, 7}, 133, 108, "AXicY2RgYGBlBBFMQIKBC8SEUuwAAiAALA=="},
		{3, 257, 9, 12, [2]int{3, 9}, 244, 190, "AXicY2RgYGBlhBNMQIKBC8RkhlCcAALxADc="},
		{1, 256, 0, 3, [2]int{3, 0}, 75, 46, "AAEAAAAFAgAAAAAKAQAAAAMACgEAAAAA"},
	} {
		calls, complete := 0, 0
		var last [2]int
		threshold := c.threshold
		body := func(tc TestCase) {
			calls++
			for range c.depth {
				tc = Clone(tc)
			}
			last = [2]int{Draw(tc, Integers(0, c.hi)), Draw(tc, Integers(0, c.second))}
			complete++
			if last[0]+last[1] >= threshold {
				tc.Fail()
			}
		}
		err := Run(body, WithSeed(100), WithTestCases(10))
		if !errors.Is(err, errPropTestFailed) || calls != c.calls || calls-complete != c.interrupted || last != c.want {
			t.Fatalf("depth %d: %v, %d calls, %d interrupted, %v", c.depth, err, calls, calls-complete, last)
		}
		if err := Run(body, WithReplay(c.encoded)); !errors.Is(err, errPropTestFailed) || calls != c.calls+1 || last != c.want {
			t.Fatalf("replay: %v", err)
		}
		threshold++
		if err := Run(body, WithReplay(c.encoded)); !errors.Is(err, errDidNotReproduce) {
			t.Fatalf("changed predicate: %v", err)
		}
	}
}
