package hegel_test

import (
	"errors"
	"fmt"
	"slices"
	"testing"

	"hegel.dev/go/hegel"
)

func TestAlarm(t *testing.T) {
	var first, last []int
	err := hegel.Run(func(tc hegel.TestCase) {
		// The count controls the number of draws but contributes nothing to the sum.
		xs := hegel.DrawCounted(tc, 10, false)
		if first == nil {
			first = xs
		}
		last = xs
		total := 0
		for _, n := range xs {
			total += n
		}
		if total >= 0 {
			tc.Fail()
		}
	}, hegel.WithSeed(275), hegel.WithTestCases(1))
	fmt.Println("first", first, "last", last)
	if !errors.Is(err, hegel.ErrPropertyFailed) || !slices.Equal(first, []int{7, 3, 3}) || len(last) != 0 {
		t.Fatalf("expected an empty counterexample, got %v (%v)", last, err)
	}
}
