# More examples

## Unused text on replay

<!-- example:unused-text:2 -->

### Motivation

A saved Boolean failure has a text choice after it. Should changing how the test reads text affect the Boolean failure?

### The property

The recording contains true followed by a lone surrogate, U+D800. A property that rejects true should reproduce the failure if it never asks for the invalid text.

### Implementation

Open [examples/example_suffix_test.go](example_suffix_test.go) after completing setup in the manual.

```go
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
```

### Run it

```sh
go test -count=1 -v -run '^TestUnreadText$' ./examples
```

Expect `draw = true` and a passing Go test. The outer test expects a counterexample. The local runner exposes `ErrPropertyFailed` so you can check the outcome without parsing a message.

### Break it

Insert `hegel.Draw(tc, hegel.Text().MinSize(1).MaxSize(1))` immediately before `reached = true` and rerun. Expect `failure did not reproduce`. Remove the extra draw.

### Understand the result

The recording has a complete text record, but a surrogate alone cannot be a Unicode scalar. The callback can still reach `Fail` on a substitute. The runner checks whether the recorded choices actually match before accepting that failure. Use `errors.Is(err, hegel.ErrDidNotReproduce)` to recognize this case.

### Explore further

Replace `tc.Fail()` with `return`. Replay also fails to reproduce, this time because the property accepts the Boolean. What extra evidence distinguishes these cases?

## What if an empty packet fails?

<!-- example:empty-alarm:2 -->

### Motivation

A sensor alarm set to zero can trip even when the device sends no readings. A long first report can hide that boundary case.

### The property

Generate a count and that many nonnegative readings. Ask whether their total always stays below zero. This is deliberately false. Check that the runner can simplify the failure to an empty packet.

### Implementation

Open [examples/example_alarm_test.go](example_alarm_test.go) after completing setup in the manual.

```go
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
```

### Run it

```sh
go test -count=1 -v -run '^TestAlarm$' ./examples
```

Expect `first [7 3 3] last []` and a passing Go test. The case budget limits generation. Shrinking and confirmation call the property again.

### Break it

Change `total >= 0` to `total >= 1` and rerun. The Go test now fails with `first [7 3 3] last [1]`. Restore zero.

### Understand the result

The empty sum is zero. A threshold of one requires a positive reading, so dropping the last reading would lose the failure. In both cases the count is recorded separately from the readings.

### Explore further

Check the same claim with a threshold of two. Can you construct two different packets with that total? Which uses fewer draws?
