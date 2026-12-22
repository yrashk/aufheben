package hegel

import (
	"fmt"
	"math"
)

type integer interface {
	~int | ~int8 | ~int16 | ~int32 | ~int64 |
		~uint | ~uint8 | ~uint16 | ~uint32 | ~uint64 | ~uintptr
}

type float interface {
	~float32 | ~float64
}

// genFunc adapts a draw closure to a [Generator]. Generators whose only state
// is captured configuration are expressed as a genFunc rather than a dedicated
// type.
type genFunc[T any] func(tc TestCase) (T, error)

//lint:ignore U1000 satisfies Generator interface; staticcheck misses generic dispatch
func (f genFunc[T]) draw(tc TestCase) (T, error) { return f(tc) }

// --- Integers ---

// fitsInt64 reports whether v is representable as an int64. Signed integer
// types are always within range; an unsigned value is only out of range when it
// exceeds math.MaxInt64.
func fitsInt64[T integer](v T) bool {
	var zero T
	if ^zero > zero { // unsigned
		return uint64(v) <= math.MaxInt64
	}
	return true
}

// Integers returns a Generator that produces integer values in [minVal, maxVal].
// For unbounded generation, use the full range of the type:
//
//	hegel.Integers[int](math.MinInt, math.MaxInt)
//	hegel.Integers[uint](0, math.MaxUint)
func Integers[T integer](minVal, maxVal T) Generator[T] {
	if minVal > maxVal {
		panic(fmt.Sprintf("Cannot have max_value=%d < min_value=%d", maxVal, minVal))
	}
	return genFunc[T](func(tc TestCase) (T, error) {
		if !fitsInt64(maxVal) {
			return 0, fmt.Errorf("unsigned bounds above MaxInt64 are unsupported")
		}
		return T(tc.native().integer(int64(minVal), int64(maxVal), false)), nil
	})
}

// Booleans returns a Generator that produces boolean values.
func Booleans() Generator[bool] {
	return WeightedBooleans(0.5)
}

// WeightedBooleans returns a Generator that produces true with probability p.
// The probability must be within [0, 1]. Values 0 and 1 produce constants
// without consuming entropy.
func WeightedBooleans(p float64) Generator[bool] {
	return genFunc[bool](func(tc TestCase) (bool, error) {
		if !(p >= 0 && p <= 1) {
			return false, fmt.Errorf("probability must be in [0,1]")
		}
		return tc.native().boolean(p, p == 0 || p == 1, p == 1, false), nil
	})
}

// --- Constants and sampling ---

// Just returns a Generator that always produces the given constant value.
func Just[T any](value T) Generator[T] {
	return genFunc[T](func(tc TestCase) (T, error) {
		return value, nil
	})
}

// SampledFrom returns a Generator that picks at random from values.
//
// Panics if values is empty.
func SampledFrom[T any](values []T) Generator[T] {
	if len(values) == 0 {
		panic("SampledFrom requires at least one element")
	}
	elements := make([]T, len(values))
	copy(elements, values)
	return genFunc[T](func(tc TestCase) (T, error) {
		idx := tc.native().integer(0, int64(len(elements)-1), false)
		return elements[idx], nil
	})
}
