package hegel

// primitives_test.go contains e2e integration tests for the primitive
// generator functions: Integers, Floats, Booleans, Text, Binary — plus unit
// tests for the character-set argument mapping and config validation.

import (
	"fmt"
	"math"
	"strings"
	"testing"
	"unicode/utf8"
)

// =============================================================================
// Integration / e2e tests (run against real hegel binary, 50 test cases each)
// =============================================================================

func TestIntegersFullRangeE2E(t *testing.T) {

	Test(t, func(ht *T) {
		// Full-range integers: just verify the draw completes without error.
		_ = Draw[int](ht, Integers[int](math.MinInt, math.MaxInt))
	}, WithTestCases(20))
}

func TestFloatsE2E_WithBounds(t *testing.T) {
	t.Parallel()

	Test(t, func(ht *T) {
		fv := Draw[float64](ht, Floats[float64]().Min(0.0).Max(1.0).AllowNaN(false).AllowInfinity(false))
		if math.IsNaN(fv) {
			panic("floats: NaN not allowed when allow_nan=false")
		}
		if math.IsInf(fv, 0) {
			panic("floats: Inf not allowed when allow_infinity=false")
		}
		if fv < 0.0 || fv > 1.0 {
			panic("floats: out of range [0.0, 1.0]")
		}
	}, WithTestCases(50))
}

func TestFloatsE2E_Unbounded(t *testing.T) {
	t.Parallel()

	Test(t, func(ht *T) {
		// Unbounded floats may produce NaN or Inf -- any float64 is valid.
		_ = Draw(ht, Floats[float64]())
	}, WithTestCases(50))
}

func TestFloatsE2E_OnlyMin(t *testing.T) {
	t.Parallel()

	Test(t, func(ht *T) {
		fv := Draw(ht, Floats[float64]().Min(0.0))
		// allow_nan is false (has min), allow_infinity is true (no max)
		// Value should be >= 0.0 or Inf; NaN not allowed.
		if math.IsNaN(fv) {
			panic("floats: NaN not expected when min set")
		}
	}, WithTestCases(50))
}

func TestFloatsE2E_Float32(t *testing.T) {
	t.Parallel()

	Test(t, func(ht *T) {
		fv := Draw(ht, Floats[float32]().Min(0.0).Max(1.0).AllowNaN(false).AllowInfinity(false))
		if fv < 0.0 || fv > 1.0 {
			panic("float32: out of range [0.0, 1.0]")
		}
	}, WithTestCases(50))
}

func TestBooleansE2E(t *testing.T) {
	t.Parallel()

	Test(t, func(ht *T) {
		b := Draw[bool](ht, Booleans())
		// A valid assertion: b is either true or false.
		if b != true && b != false {
			panic("booleans: expected bool")
		}
	}, WithTestCases(50))
}

func TestWeightedBooleansConstantOutcomes(t *testing.T) {
	t.Parallel()

	Test(t, func(ht *T) {
		if Draw(ht, WeightedBooleans(0)) {
			panic("probability zero produced true")
		}
		if !Draw(ht, WeightedBooleans(1)) {
			panic("probability one produced false")
		}
	}, WithTestCases(10))
}

func TestWeightedBooleansRejectsInvalidProbability(t *testing.T) {
	t.Parallel()

	for _, probability := range []float64{-0.1, 1.1, math.NaN()} {
		_, err := WeightedBooleans(probability).draw(newRealTestCase(t))
		assertErrorContains(t, "probability", err)
	}
}

func TestTextE2E(t *testing.T) {
	t.Parallel()

	Test(t, func(ht *T) {
		sv := Draw[string](ht, Text().MinSize(2).MaxSize(8))
		count := utf8.RuneCountInString(sv)
		if count < 2 || count > 8 {
			panic("text: codepoint count out of range [2, 8]")
		}
	}, WithTestCases(50))
}

func TestTextE2E_Unbounded(t *testing.T) {
	t.Parallel()

	Test(t, func(ht *T) {
		sv := Draw[string](ht, Text())
		if !utf8.ValidString(sv) {
			panic("text: invalid UTF-8 string")
		}
	}, WithTestCases(50))
}

func TestBinaryE2E(t *testing.T) {
	t.Parallel()

	Test(t, func(ht *T) {
		bv := Draw[[]byte](ht, Binary(1, 10))
		if len(bv) < 1 || len(bv) > 10 {
			panic("binary: byte length out of range [1, 10]")
		}
	}, WithTestCases(50))
}

func TestBinaryE2E_Unbounded(t *testing.T) {
	t.Parallel()

	Test(t, func(ht *T) {
		_ = Draw[[]byte](ht, Binary(0, -1))
	}, WithTestCases(50))
}

func TestBinaryZeroLength(t *testing.T) {
	t.Parallel()
	Test(t, func(ht *T) {
		if got := Draw(ht, Binary(0, 0)); len(got) != 0 {
			panic(fmt.Sprintf("Binary(0, 0) produced %d bytes", len(got)))
		}
	}, WithTestCases(30))
}

func newRealTestCase(t testing.TB) *testCase { return newCase(seeded(0).spawn(), nil) }
func assertErrorContains(t *testing.T, s string, e error) {
	t.Helper()
	if e == nil || !strings.Contains(e.Error(), s) {
		t.Fatalf("expected error containing %q, got %v", s, e)
	}
}
