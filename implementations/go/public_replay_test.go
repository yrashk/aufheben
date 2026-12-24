package hegel_test

import (
	"errors"
	"testing"

	"hegel.dev/go/hegel"
)

func TestReplayVerdictRequiresCompatibleDraws(t *testing.T) {
	called := false
	err := hegel.Run(func(tc hegel.TestCase) {
		hegel.Draw(tc, hegel.Booleans())
		hegel.Draw(tc, hegel.Text().MinSize(1).MaxSize(1))
		called = true
		tc.Fail()
	}, hegel.WithReplay("AAIAAAABAQQBAAAAANgAAA=="))
	if !called || !errors.Is(err, hegel.ErrDidNotReproduce) || errors.Is(err, hegel.ErrPropertyFailed) {
		t.Fatalf("incompatible replay was mistaken for a counterexample: %v", err)
	}
}

func TestForcedFlagsClaimReplayPositions(t *testing.T) {
	property := func(tc hegel.TestCase) {
		first := hegel.Draw(tc, hegel.WeightedBooleans(1))
		v := hegel.Draw(tc, hegel.Integers(1, 9))
		last := hegel.Draw(tc, hegel.WeightedBooleans(0))
		if first && v == 6 && !last {
			tc.Fail()
		}
	}
	// [5, 6] becomes [true, 6, false]. [5] lacks the ordinary integer.
	if err := hegel.Run(property, hegel.WithReplay("AAIAAAAACgEAAAAFAAoBAAAABg==")); !errors.Is(err, hegel.ErrPropertyFailed) {
		t.Fatalf("forced slots did not reproduce: %v", err)
	}
	if err := hegel.Run(property, hegel.WithReplay("AAEAAAAACgEAAAAF")); !errors.Is(err, hegel.ErrDidNotReproduce) {
		t.Fatalf("missing integer accepted: %v", err)
	}
}
