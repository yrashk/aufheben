package hegel

import (
	"math"
	"math/bits"
	"slices"
	"sort"
)

// SplitMix64 seeds xoshiro256++. Every child draws both parameter sets
// before it generates the first value, including in a boolean-only case.
type stream struct {
	s      [4]uint64
	ints   [4]float64
	floats [17]float64
}

func seeded(seed uint64) *stream {
	r := new(stream)
	for i := range r.s {
		seed += 0x9e3779b97f4a7c15
		z := seed
		z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9
		z = (z ^ (z >> 27)) * 0x94d049bb133111eb
		r.s[i] = z ^ (z >> 31)
	}
	return r
}
func (r *stream) word() uint64 {
	a, b, c, d := r.s[0], r.s[1], r.s[2], r.s[3]
	v := a + bits.RotateLeft64(a+d, 23)
	c ^= a
	d ^= b
	r.s = [4]uint64{a ^ d, b ^ c, c ^ (b << 17), bits.RotateLeft64(d, 45)}
	return v
}
func (r *stream) unit() float64 { return float64(r.word()>>11) / 0x1p53 }
func (r *stream) index(n int) int {
	hi, lo := bits.Mul32(uint32(n), uint32(r.word()>>32))
	if lo > -uint32(n) {
		next, _ := bits.Mul32(uint32(n), uint32(r.word()>>32))
		_, carry := bits.Add32(lo, next, 0)
		hi += carry
	}
	return int(hi)
}
func (r *stream) gamma(a float64) float64 {
	if a < 1 {
		return r.gamma(a+1) * math.Pow(r.unit(), 1/a)
	}
	d := a - 1.0/3
	c := 1 / math.Sqrt(9*d)
	for {
		x := math.Sqrt(-2*math.Log(1-r.unit())) * math.Cos(2*math.Pi*r.unit())
		t := 1 + c*x
		if t <= 0 {
			continue
		}
		v, u := t*t*t, r.unit()
		if u < 1-0.0331*x*x*x*x || math.Log(u) < 0.5*x*x+d*(1-v+math.Log(v)) {
			return d * v
		}
	}
}
func (r *stream) spawn() *stream {
	child := &stream{s: [4]uint64{r.word(), r.word(), r.word(), r.word()}, ints: [4]float64{.08, .8, .12, 2.2}, floats: [17]float64{.25, .25, .25, .25, .25, .25, .25, .25, .25, .125, .125, .125, .125, .125, .25, .25, 4}}
	for _, xs := range [][]float64{child.ints[:], child.floats[:]} {
		total := 0.0
		for i, a := range xs {
			xs[i] = child.gamma(a)
			total += xs[i]
		}
		for i := range xs {
			xs[i] /= total
		}
	}
	return child
}
func (r *stream) coin(q float64) bool { return int(r.word()&255) >= min(255, max(1, int(256*(1-q)))) }

// The uniform fallback multiplies a 128-bit draw by the range size.
// Accumulate the product in three words, consuming the low word first.
func (r *stream) uniform(n uint64) uint64 {
	product := func() (uint64, uint64, uint64) {
		h, l := bits.Mul64(r.word(), n)
		top, m := bits.Mul64(r.word(), n)
		m, c := bits.Add64(m, h, 0)
		return top + c, m, l
	}
	hi, mid, lo := product()
	if mid == math.MaxUint64 && lo > -n {
		next, _, _ := product()
		_, carry := bits.Add64(lo, next, 0)
		hi += carry
	}
	return hi
}

var special, diffuse = integerPools()

func integerPools() ([]int64, []int64) {
	var a, b []int64
	for i := int64(-8); i <= 8; i++ {
		a = append(a, i)
	}
	for k := 4; k <= 13; k++ {
		x := int64(1) << k
		a = append(a, -x, 1-x, x-1, x)
	}
	for _, k := range []int{15, 31, 63} {
		x := int64(1) << k
		a = append(a, -x, x-1)
	}
	bases := []int64{510510, 6469693230, 304250263527210}
	for k := 16; k <= 62; k++ {
		bases = append(bases, int64(1)<<k)
	}
	for f, k := int64(1), int64(1); k <= 20; k++ {
		f *= k
		if k >= 9 {
			bases = append(bases, f)
		}
	}
	for x := int64(100000); x <= 1e18 && x > 0; x *= 10 {
		bases = append(bases, x)
	}
	for _, x := range bases {
		for v := x - 1; v <= x+1; v++ {
			b = append(b, v, -v)
		}
	}
	b = append(b, math.MinInt64, math.MinInt64+1, math.MaxInt64)
	slices.Sort(a)
	slices.Sort(b)
	return a, slices.Compact(b)
}
func nonnegative(xs []int64) []uint64 {
	var us []uint64
	for _, x := range xs {
		if x >= 0 {
			us = append(us, uint64(x))
		}
	}
	return us
}

var unsignedSpecial = nonnegative(special)
var unsignedDiffuse = append(nonnegative(diffuse), 1<<63, 1<<63+1, 1e19-1, 1e19, 1e19+1, math.MaxUint64)

func within[T int64 | uint64](xs []T, lo, hi T) []T {
	a, _ := slices.BinarySearch(xs, lo)
	b := sort.Search(len(xs), func(i int) bool { return xs[i] > hi })
	return xs[a:b]
}
func outer(x float64) float64 {
	z := math.Log2(1+math.Abs(x)) / 13
	return .5 + math.Copysign(.5, x)*(z/math.Sqrt(2+z*z))
}

var left, right = outer(-256), outer(256)
var density = 0.35355339059327423 * math.Pow(1+math.Pow(math.Log2(257)/13, 2)/2, -1.5) / (13 * 257 * math.Log(2))
var alpha = 1 / (512*density + (1 - (right - left)))
var beta, edge = alpha * density * 512, alpha * left

func cdf(x float64) float64 {
	if x < -256 {
		return alpha * outer(x)
	}
	if x <= 256 {
		return edge + beta*((x+256)/512)
	}
	return edge + beta + alpha*(outer(x)-right)
}
func inverse(u float64) float64 {
	if u > edge && u < edge+beta {
		return -256 + 512*((u-edge)/beta)
	}
	p := u / alpha
	if u > edge {
		p = right + (u-edge-beta)/alpha
	}
	y := 13 * ((2*p - 1) / math.Sqrt(2*p*(1-p)))
	return math.Copysign(math.Expm1(math.Abs(y)*math.Log(2)), y)
}
func (r *stream) integer(lo, hi int64) int64 {
	return sampleInteger(r, lo, hi, special, diffuse, -0x1p63, 0x1p63)
}
func sampleInteger[T int64 | uint64](r *stream, lo, hi T, special, diffuse []T, lower, upper float64) T {
	if lo > hi {
		panic("empty integer range")
	}
	if lo == hi || r == nil {
		return min(hi, max(lo, 0))
	}
	u := r.unit()
	width := uint64(hi) - uint64(lo)
	if width < 256 {
		pool := append([]T{lo, hi}, within(special, lo, hi)...)
		pool = append(pool, within(diffuse, lo, hi)...)
		slices.Sort(pool)
		pool = slices.Compact(pool)
		if u < min(.5, .01*float64(len(pool))) {
			return pool[r.index(len(pool))]
		}
	} else {
		cut := r.ints[0]
		if u < cut {
			return [4]T{lo, hi, lo + 1, hi - 1}[r.index(4)]
		}
		for i, xs := range [][]T{special, diffuse} {
			cut += r.ints[i+1]
			if u < cut {
				pool := within(xs, lo, hi)
				if len(pool) > 0 {
					return pool[r.index(len(pool))]
				}
			}
		}
	}
	a, b := cdf(float64(lo)-.5), cdf(float64(hi)+.5)
	if b-a < 1e-13 {
		return lo + T(r.uniform(width+1))
	}
	v := inverse(a + r.unit()*(b-a))
	if v >= upper {
		return hi
	}
	if v <= lower {
		return lo
	}
	return min(hi, max(lo, T(math.Round(v))))
}

func (r *stream) between(a, b uint64) uint64 {
	n := b - a + 1
	if n == 0 {
		return r.word()
	}
	hi, lo := bits.Mul64(r.word(), n)
	if lo > -n {
		next, _ := bits.Mul64(r.word(), n)
		_, carry := bits.Add64(lo, next, 0)
		hi += carry
	}
	return a + hi
}
