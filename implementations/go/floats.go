package hegel

import (
	"errors"
	"math"
	"math/bits"
	"slices"
	"unsafe"
)

// --- Floats ---

// FloatGenerator configures and generates floating-point values of type T.
// Use [Floats] to create one, then chain builder methods to configure bounds
// and behavior. Invalid configurations panic on the first [Draw] call.
type FloatGenerator[T float] struct {
	minVal     *float64
	maxVal     *float64
	allowNaN   *bool
	allowInf   *bool
	excludeMin bool
	excludeMax bool
}

// Floats returns a FloatGenerator that produces floating-point values of type T.
// Configure bounds and behavior by chaining builder methods.
//
//	hegel.Floats[float64]()                         // any float64 including NaN and Inf
//	hegel.Floats[float64]().Min(0).Max(1)           // bounded [0, 1]
//	hegel.Floats[float32]().Min(0).ExcludeMin()     // (0, +Inf)
func Floats[T float]() FloatGenerator[T] {
	return FloatGenerator[T]{}
}

// Min sets the minimum value for the float generator.
func (g FloatGenerator[T]) Min(v T) FloatGenerator[T] {
	f := float64(v)
	g.minVal = &f
	return g
}

// Max sets the maximum value for the float generator.
func (g FloatGenerator[T]) Max(v T) FloatGenerator[T] {
	f := float64(v)
	g.maxVal = &f
	return g
}

// AllowNaN sets whether the generator may produce NaN values.
// Default: true when no bounds are set, false otherwise.
func (g FloatGenerator[T]) AllowNaN(v bool) FloatGenerator[T] {
	g.allowNaN = &v
	return g
}

// AllowInfinity sets whether the generator may produce infinite values.
// Default: true unless both bounds are set.
func (g FloatGenerator[T]) AllowInfinity(v bool) FloatGenerator[T] {
	g.allowInf = &v
	return g
}

// ExcludeMin excludes the lower bound from the generated range.
func (g FloatGenerator[T]) ExcludeMin() FloatGenerator[T] {
	g.excludeMin = true
	return g
}

// ExcludeMax excludes the upper bound from the generated range.
func (g FloatGenerator[T]) ExcludeMax() FloatGenerator[T] {
	g.excludeMax = true
	return g
}

func (g FloatGenerator[T]) draw(tc TestCase) (T, error) {
	hasMin := g.minVal != nil
	hasMax := g.maxVal != nil

	nan := !hasMin && !hasMax
	if g.allowNaN != nil {
		nan = *g.allowNaN
	}
	inf := !hasMin || !hasMax
	if g.allowInf != nil {
		inf = *g.allowInf
	}

	width := uint32(unsafe.Sizeof(T(1.0)) * 8)
	minVal := math.Inf(-1)
	if hasMin {
		minVal = *g.minVal
	}
	maxVal := math.Inf(1)
	if hasMax {
		maxVal = *g.maxVal
	}
	// The smallest positive magnitude the engine may draw; the width-specific
	// smallest subnormal imposes no restriction.
	smallestNonzero := math.SmallestNonzeroFloat64
	if width == 32 {
		smallestNonzero = math.SmallestNonzeroFloat32
	}
	if g.excludeMin {
		if !hasMin {
			return 0, errors.New("missing lower endpoint")
		}
		minVal = nextWidth(minVal, math.Inf(1), width == 32)
	}
	if g.excludeMax {
		if !hasMax {
			return 0, errors.New("missing upper endpoint")
		}
		maxVal = nextWidth(maxVal, math.Inf(-1), width == 32)
	}
	if !(minVal <= maxVal) || (minVal == 0 && maxVal == 0 && !math.Signbit(minVal) && math.Signbit(maxVal)) {
		return 0, errors.New("invalid float interval")
	}
	x := tc.native().floating(object{"width": int64(width), "lo": minVal, "hi": maxVal, "allow_nan": nan, "allow_infinity": inf, "snm": smallestNonzero})
	return T(x), nil
}
func nextWidth(x, y float64, narrow bool) float64 {
	if narrow {
		return float64(math.Nextafter32(float32(x), float32(y)))
	}
	return math.Nextafter(x, y)
}
func finite(v float64) bool { return !math.IsInf(v, 0) && !math.IsNaN(v) }
func floatTag(x float64) any {
	if finite(x) && math.Float64bits(x) != 1<<63 {
		return x
	}
	return []any{"float", math.Float64bits(x)}
}
func floatValue(v any, def float64) float64 {
	switch x := v.(type) {
	case float64:
		return x
	case int64:
		return float64(x)
	case nil:
		return def
	}
	panic("invalid float endpoint")
}

const mantissa = 1<<52 - 1

func (tc *testCase) floating(p object) float64 {
	r := tc.rng
	narrow := p["width"] == int64(32)
	e, m, largest := 1023, 52, math.MaxFloat64
	if narrow {
		e, m, largest = 127, 23, math.MaxFloat32
	}
	normal, tiny := math.Ldexp(1, 1-e), math.Ldexp(1, 1-e-m)
	lo, hi := floatValue(p["lo"], math.Inf(-1)), floatValue(p["hi"], math.Inf(1))
	if narrow && (float64(float32(lo)) != lo || float64(float32(hi)) != hi) {
		panic("inexact binary32 endpoint")
	}
	// Exclusive endpoints step at the public width and skip both zeros.
	if p["lo_open"] == true {
		if !finite(lo) {
			panic("missing lower endpoint")
		}
		lo = nextWidth(lo, math.Inf(1), narrow)
	}
	if p["hi_open"] == true {
		if !finite(hi) {
			panic("missing upper endpoint")
		}
		hi = nextWidth(hi, math.Inf(-1), narrow)
	}
	if lo > hi || lo == 0 && hi == 0 && !math.Signbit(lo) && math.Signbit(hi) {
		panic("empty float interval")
	}
	nan, ok := p["allow_nan"].(bool)
	if !ok {
		nan = math.IsInf(lo, -1) && math.IsInf(hi, 1)
	}
	inf, ok := p["allow_infinity"].(bool)
	if !ok {
		inf = math.IsInf(lo, -1) || math.IsInf(hi, 1)
	}
	snm := normal
	if lo < normal && hi > -normal {
		snm = tiny
	}
	snm = floatValue(p["snm"], snm)
	simplestPositive := func(a, b float64) float64 {
		if math.Ceil(a) <= b {
			return math.Ceil(a)
		}
		l, h := math.Float64bits(a), math.Float64bits(b)
		for h&mantissa != 0 && h&(h-1) >= l {
			h &= h - 1
		}
		return math.Float64frombits(h)
	}
	simplest := 0.0
	if hi == 0 {
		simplest = hi
	}
	if lo > 0 {
		simplest = simplestPositive(max(lo, snm), hi)
	} else if hi < 0 {
		simplest = -simplestPositive(max(-hi, snm), -lo)
	}
	valid := func(x float64) bool {
		if math.IsNaN(x) {
			return nan
		}
		if math.IsInf(x, 0) && !inf || x < lo || x > hi {
			return false
		}
		if x == 0 {
			if math.Signbit(x) {
				return math.Float64bits(lo) != 0
			}
			return !math.Signbit(hi)
		}
		return math.Abs(x) >= snm
	}
	flip := func() bool { return r.word()>>63 != 0 }
	pick := func(xs ...float64) (float64, bool) {
		var pool []uint64
		for _, x := range xs {
			b := math.Float64bits(x)
			if valid(x) && !slices.Contains(pool, b) {
				pool = append(pool, b)
			}
		}
		if len(pool) == 0 {
			return 0, false
		}
		return math.Float64frombits(pool[r.index(len(pool))]), true
	}
	signed := func(sample func(float64, float64) (float64, bool)) (float64, bool) {
		first := flip()
		for _, negative := range []bool{first, !first} {
			a, b := lo, hi
			if negative {
				a, b = -hi, -lo
			}
			a = max(snm, a)
			b = min(math.MaxFloat64, b)
			if a <= b {
				if x, ok := sample(a, b); ok {
					if negative {
						x = -x
					}
					return x, true
				}
			}
		}
		return 0, false
	}
	band := func(start, end float64) (float64, bool) {
		return signed(func(a, b float64) (float64, bool) {
			l, h := math.Float64bits(max(a, start)), math.Float64bits(min(b, end))
			if l > h {
				return 0, false
			}
			base := r.between(l>>52, h>>52) << 52
			return math.Float64frombits(r.between(max(l, base), min(h, base+mantissa))), true
		})
	}
	integer := func(half bool) (float64, bool) {
		return signed(func(a, b float64) (float64, bool) {
			shift, least, limit := 0.0, 1.0, math.Ldexp(1, m+1)
			if half {
				shift, least, limit = .5, 0, math.Ldexp(1, m)-1
			}
			left, right := max(least, math.Ceil(a-shift)), min(limit, math.Floor(b-shift))
			if left > right {
				return 0, false
			}
			l, h := uint64(left), uint64(right)
			k := bits.Len64(l) + r.index(bits.Len64(h)-bits.Len64(l)+1)
			v := uint64(1) << k
			return float64(r.between(max(l, v>>1), min(h, v-1))) + shift, true
		})
	}
	repr := func(v float64) uint64 {
		if narrow {
			return uint64(math.Float32bits(float32(v)))
		}
		return math.Float64bits(v)
	}
	real := func(v uint64) float64 {
		if narrow {
			return float64(math.Float32frombits(uint32(v)))
		}
		return math.Float64frombits(v)
	}
	boundary := func(one bool) (float64, bool) {
		return signed(func(a, b float64) (float64, bool) {
			l, h := repr(a), repr(min(b, largest))
			if one {
				center := repr(1)
				span := uint64(1) << (m - 1 - r.index(m))
				sides := [][2]uint64{{center, center + span - 1}, {center - 2*span + 1, center - 1}}
				if flip() {
					slices.Reverse(sides)
				}
				for _, s := range sides {
					if x, y := max(l, s[0]), min(h, s[1]); x <= y {
						return real(r.between(x, y)), true
					}
				}
			} else if first, last := max(1, (l+(1<<m)-1)>>m), h>>m; first <= last {
				v := r.between(first, last) << m
				if flip() && v > l {
					v--
				}
				return real(v), true
			}
			return 0, false
		})
	}
	fraction := func() (float64, bool) {
		var q, n, div uint64
		if flip() {
			q = uint64(math.Pow10(1 + r.index(8)))
			n = r.between(1, 100*q)
			div = 5
		} else {
			q = 2*r.between(1, 500) + 1
			n = r.between(1, 300)
			div = q
		}
		if n%div == 0 {
			n++
		}
		x := float64(n) / float64(q)
		if flip() {
			x = -x
		}
		if valid(x) {
			return x, true
		}
		if valid(-x) {
			return -x, true
		}
		if finite(hi - lo) {
			d := 2*r.between(1, 500) + 1
			return lo + (hi-lo)*(float64(r.between(1, d-1))/float64(d)), true
		}
		return 0, false
	}
	category := func(i int) (float64, bool) {
		switch i {
		case 0:
			neighbor := func(x float64) float64 {
				if !narrow && x == 0 && math.Signbit(x) {
					return 0
				}
				return nextWidth(x, math.Inf(1), narrow)
			}
			return pick(lo, hi, neighbor(lo), lo+1, hi-1, -neighbor(-hi))
		case 1:
			return band(normal, math.Nextafter(.1, 0))
		case 2:
			return band(tiny, normal-tiny)
		case 3:
			return boundary(true)
		case 4, 5:
			return integer(i == 5)
		case 6:
			return band(math.Ldexp(1, e), largest)
		case 7, 8:
			k, shift := (1+e)/2, 1
			if i == 8 {
				k, shift = (1-e)/2, 2
			}
			return band(math.Ldexp(1, k-shift), math.Nextafter(math.Ldexp(1, k+1), 0))
		case 9:
			if nan {
				sign := r.word() & (1 << 63)
				payload := uint64(1) << 51
				if !flip() {
					payload = r.between(1, mantissa)
				}
				return math.Float64frombits(sign | 0x7ff0000000000000 | payload), true
			}
		case 10:
			return pick(math.Inf(1), math.Inf(-1))
		case 11:
			return pick(largest, -largest)
		case 12:
			limit := math.Ldexp(1, m+1)
			return pick(limit, -limit)
		case 13:
			return pick(0, math.Copysign(0, -1))
		case 14:
			return boundary(false)
		case 15:
			return fraction()
		}
		return 0, false
	}
	sample := func() float64 {
		if i := len(tc.nodes); i < len(tc.prefix) {
			if x, ok := rawFloat(tc.prefix[i]); ok && valid(x) {
				return x
			}
			return simplest
		}
		if r == nil {
			return simplest
		}
		u, acc := r.unit(), 0.0
		for i, w := range r.floats {
			acc += w
			if u < acc {
				if x, ok := category(i); ok && valid(x) {
					return x
				}
				break
			}
		}
		if flip() {
			if x, ok := band(snm, math.MaxFloat64); ok {
				return x
			}
		}
		t := r.unit()
		x := max(lo, -math.MaxFloat64)*(1-t) + min(hi, math.MaxFloat64)*t
		if valid(x) {
			return x
		}
		return simplest
	}
	raw := sample()
	constraints := object{"min_value": floatTag(lo), "max_value": floatTag(hi), "allow_nan": nan, "allow_infinity": inf, "smallest_nonzero_magnitude": snm}
	tc.nodes = append(tc.nodes, node{"float", floatTag(raw), false, constraints})
	if narrow && finite(raw) {
		x := float64(float32(raw))
		if !finite(x) {
			a, b := max(lo, -math.MaxFloat32), min(hi, math.MaxFloat32)
			// Round the product separately before cancellation at the upper bound.
			scaled := float64((b - a) * (float64(math.Float64bits(raw)&mantissa) / mantissa))
			mapped := a + scaled
			if mapped != 0 && math.Abs(mapped) < snm {
				mapped = snm
				if snm > b {
					mapped = -snm
				}
			}
			// On equality take the endpoint, including its zero sign.
			if mapped <= a {
				mapped = a
			}
			if mapped >= b {
				mapped = b
			}
			x = float64(float32(mapped))
		}
		return x
	}
	return raw
}
