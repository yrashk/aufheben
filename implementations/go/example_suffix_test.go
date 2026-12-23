package hegel_test

import (
	"errors"
	"testing"

	"hegel.dev/go/hegel"
)

func TestUnreadText(t *testing.T) {
	const saved = "AAIAAAABAQQBAAAAANgAAA=="
	reached := false
	err := hegel.Run(func(tc hegel.TestCase) {
		// This replay needs only the Boolean that precedes the text.
		if hegel.Draw(tc, hegel.Booleans()) {
			reached = true
			tc.Fail()
		}
	}, hegel.WithReplay(saved))
	if !errors.Is(err, hegel.ErrPropertyFailed) || !reached {
		t.Fatalf("failure did not reproduce (%v)", err)
	}
}
