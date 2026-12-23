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
