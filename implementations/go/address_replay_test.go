package hegel

import (
	"errors"
	"math"
	"math/big"
	"testing"
)

func TestAddressReplay(t *testing.T) {
	// Test the last address in fc00::/7 and both unrestricted words.
	high := new(big.Int).Sub(power(121), big.NewInt(1))
	for _, c := range []struct {
		hosts []any
		want  string
	}{
		{[]any{int64(1), int64(18), high}, "fdff:ffff:ffff:ffff:ffff:ffff:ffff:ffff"},
		{[]any{int64(0), uint64(math.MaxUint64), uint64(math.MaxUint64)}, "ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff"},
	} {
		encoded, err := blob(c.hosts)
		if err != nil {
			t.Fatal(err)
		}
		body := func(tc TestCase) {
			if Draw(tc, IPAddresses().IPv6()).String() == c.want {
				tc.Fail()
			}
		}
		if err := replay(body, encoded); !errors.Is(err, errPropTestFailed) {
			t.Errorf("replay %s: %v", c.want, err)
		}
		if err := replay(func(tc TestCase) { Draw(tc, IPAddresses().IPv6()) }, encoded); !errors.Is(err, errDidNotReproduce) {
			t.Errorf("changed predicate: %v", err)
		}
	}
	for _, bad := range [][]any{
		{int64(1), int64(18)},
		{int64(1), int64(18), power(121)},
		{int64(0), int64(-1), int64(0)},
		{int64(0), true, int64(0)},
	} {
		encoded, err := blob(bad)
		if err != nil {
			t.Fatal(err)
		}
		if err := replay(func(tc TestCase) { Draw(tc, IPAddresses().IPv6()); tc.Fail() }, encoded); !errors.Is(err, errDidNotReproduce) {
			t.Errorf("invalid fields %v: %v", bad, err)
		}
	}
}
