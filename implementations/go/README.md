# Go

<!-- manual:2 -->

Can a search return no matches? Generate slices of different lengths to catch the assumption that every result has a first element.

## Set up

Use Go 1.26.12 or later. The local module needs only the standard library. Start at the repository root.

```sh
cd implementations/go
go version
```

## Write a property

Create `slice_test.go`.

```go
package hegel_test

import (
    "testing"

    "hegel.dev/go/hegel"
)

func TestSliceLimit(t *testing.T) {
    hegel.Test(t, func(tc *hegel.T) {
        // Limit the length independently of the range of each element.
        xs := hegel.Draw(tc, hegel.Lists(hegel.Integers(-10, 10)).MaxSize(8))
        if len(xs) > 8 {
            tc.Fail()
        }
    }, hegel.WithSeed(17))
}
```

`Lists` draws both a length and the elements. `MaxSize(8)` caps the length without excluding an empty slice. Calling `tc.Fail()` marks the current example as a counterexample.

## Run it

```sh
go test -count=1 -v -run '^TestSliceLimit$'
```

Look for `--- PASS: TestSliceLimit`. The `-count=1` flag runs the test even if Go has cached an earlier success.

## See it fail

Change the condition to `len(xs) == 0 || len(xs) > 8` and rerun. The empty slice now fails. Remove the empty check to allow searches with no results.

## Try it yourself

Loop over the elements and call `tc.Fail()` for any value outside `[-10, 10]`.

## Test a function

Create `fee_test.go`. A delivery costs two dollars per item up to a twelve-dollar cap. Compare the charge to both constraints.

```go
package hegel_test

import (
    "testing"

    "hegel.dev/go/hegel"
)

func deliveryFee(items int) int {
    return min(2*items, 12)
}

func TestDeliveryFee(t *testing.T) {
    hegel.Test(t, func(tc *hegel.T) {
        // A zero item count exercises the empty order policy.
        n := hegel.Draw(tc, hegel.Integers(0, 20))
        fee := deliveryFee(int(n))
        if fee > 12 || (n <= 6 && fee != 2*int(n)) || (n > 6 && fee != 12) {
            tc.Fail()
        }
    }, hegel.WithSeed(7), hegel.WithTestCases(64))
}
```

```sh
go test -count=1 -v -run '^TestDeliveryFee$'
```

Expect `--- PASS: TestDeliveryFee`. Replace `min(2*items, 12)` with `2*items`. Seven items cost fourteen dollars, which violates the cap. Restore `min` after the next step.

## What could still pass?

The check covers both sides of the cap but samples only small orders. Doubling the largest machine integer before applying the cap can overflow. Exercise that input directly, or cap the quantity before multiplying.

## Repeat a failure

With the bug present, rerun the same command. The test prints a `hegel.WithReplay("…")` option. Copy the whole option in place of `hegel.WithSeed(7)` and run again to replay the recorded choices. Keep the generator unchanged. After fixing the fee, remove the replay option and restore the seed to resume generation.
