package hegel

import (
	"math"
	"math/big"
	"slices"
)

// BigIntegers draws arbitrary-precision integers from the inclusive interval.
// Neither the caller's bounds nor returned values alias recorded choices.
func BigIntegers(lo, hi *big.Int) Generator[*big.Int] {
	if lo == nil || hi == nil || lo.Cmp(hi) > 0 {
		panic("BigIntegers requires ordered, non-nil bounds")
	}
	a, b := new(big.Int).Set(lo), new(big.Int).Set(hi)
	return genFunc[*big.Int](func(tc TestCase) (*big.Int, error) {
		return tc.native().bigInteger(a, b), nil
	})
}

func (tc *testCase) bigInteger(lo, hi *big.Int) *big.Int {
	tc.startSpan(labelFromName("int"))
	defer tc.stopSpan(false)
	if lo.Cmp(hi) > 0 {
		panic("empty integer range")
	}
	x := clampBig(new(big.Int), lo, hi)
	if i := len(tc.nodes); i < len(tc.prefix) {
		switch tc.prefix[i].(type) {
		case int64, uint64, *big.Int:
			x = clampBig(asBig(tc.prefix[i]), lo, hi)
		}
	} else if tc.rng != nil && lo.Cmp(hi) != 0 {
		x = tc.rng.sampleBig(lo, hi)
	}
	tc.nodes = append(tc.nodes, node{"integer", x, false, object{"min_value": lo, "max_value": hi, "weights": nil, "shrink_towards": int64(0)}})
	return new(big.Int).Set(x)
}

func clampBig(x, lo, hi *big.Int) *big.Int {
	if x.Cmp(lo) < 0 {
		return lo
	}
	if x.Cmp(hi) > 0 {
		return hi
	}
	return x
}
func power(n int) *big.Int       { return new(big.Int).Lsh(big.NewInt(1), uint(n)) }
func rounded(x float64) *big.Int { v, _ := big.NewFloat(math.Round(x)).Int(nil); return v }

var bigSpecial = func() []*big.Int {
	var xs []*big.Int
	for _, x := range special {
		xs = append(xs, big.NewInt(x))
	}
	return xs
}()
var bigDiffuse = func() []*big.Int {
	var xs []*big.Int
	for _, x := range largeDiffuse {
		xs = append(xs, x, new(big.Int).Neg(x))
	}
	slices.SortFunc(xs, (*big.Int).Cmp)
	return xs
}()

func inRange(xs []*big.Int, lo, hi *big.Int) []*big.Int {
	i, _ := slices.BinarySearchFunc(xs, lo, (*big.Int).Cmp)
	j, found := slices.BinarySearchFunc(xs, hi, (*big.Int).Cmp)
	if found {
		j++
	}
	return xs[i:j]
}
func (r *stream) sampleBig(lo, hi *big.Int) *big.Int {
	u := r.unit()
	width := new(big.Int).Sub(hi, lo)
	wide := lo.Cmp(new(big.Int).Neg(power(127))) < 0 || hi.Cmp(power(127)) >= 0
	pick := func(xs []*big.Int) *big.Int { return xs[r.index(len(xs))] }
	if !wide && width.BitLen() <= 8 {
		pool := append([]*big.Int{lo, hi}, inRange(bigSpecial, lo, hi)...)
		pool = append(pool, inRange(bigDiffuse, lo, hi)...)
		slices.SortFunc(pool, (*big.Int).Cmp)
		pool = slices.CompactFunc(pool, func(a, b *big.Int) bool { return a.Cmp(b) == 0 })
		if u < min(.5, .01*float64(len(pool))) {
			return pick(pool)
		}
	} else {
		cut := r.ints[0]
		if u < cut {
			if width.Cmp(big.NewInt(1)) == 0 {
				return pick([]*big.Int{lo, hi})
			}
			pool := []*big.Int{lo, hi, new(big.Int).Add(lo, big.NewInt(1))}
			if width.Cmp(big.NewInt(2)) > 0 {
				pool = append(pool, new(big.Int).Sub(hi, big.NewInt(1)))
			}
			return pick(pool)
		}
		cut += r.ints[1]
		if u < cut {
			if xs := inRange(bigSpecial, lo, hi); len(xs) > 0 {
				return pick(xs)
			}
		}
		if u < cut+r.ints[2] {
			xs := bigDiffuse
			if wide {
				xs = nil
				for i := 1; i <= min(128, width.BitLen()); i++ {
					xs = append(xs, power(i), new(big.Int).Neg(power(i)))
				}
				slices.SortFunc(xs, (*big.Int).Cmp)
			}
			if pool := inRange(xs, lo, hi); len(pool) > 0 {
				return pick(pool)
			}
		}
		if wide {
			return r.largeMagnitude(lo, hi)
		}
	}
	l, _ := lo.Float64()
	h, _ := hi.Float64()
	a, b := cdf(l-.5), cdf(h+.5)
	if b-a >= 1e-13 {
		return clampBig(rounded(inverse(a+r.unit()*(b-a))), lo, hi)
	}
	// Inclusive 128-bit multiply-high fallback, low word first.
	n := width.Add(width, big.NewInt(1))
	product := func() *big.Int {
		low := new(big.Int).SetUint64(r.word())
		high := new(big.Int).SetUint64(r.word())
		high.Lsh(high, 64)
		low.Or(low, high)
		return low.Mul(low, n)
	}
	p := product()
	size := power(128)
	if new(big.Int).Mod(p, size).Cmp(new(big.Int).Sub(size, n)) > 0 {
		q := product()
		p.Add(p, q.Rsh(q, 128))
	}
	p.Rsh(p, 128)
	return p.Add(lo, p)
}

// Outside i128, sample a bit length first. Each offset byte consumes a
// fresh next_u32, even when only a few bits of that byte are needed.
func (r *stream) largeMagnitude(lo, hi *big.Int) *big.Int {
	center := clampBig(new(big.Int), lo, hi)
	below, above := new(big.Int).Sub(center, lo), new(big.Int).Sub(hi, center)
	span := above
	if below.Cmp(above) > 0 {
		span = below
	}
	f, _ := span.Float64()
	a, b := cdf(-.5), cdf(min(f, math.MaxFloat64)+.5)
	width := min(span.BitLen(), rounded(inverse(a+r.unit()*(b-a))).BitLen())
	m := new(big.Int)
	if width > 0 {
		floor := power(width - 1)
		room := new(big.Int).Sub(span, floor)
		if room.Cmp(floor) >= 0 {
			room.Sub(floor, big.NewInt(1))
		}
		n := room.BitLen()
		data := make([]byte, (n+7)/8)
		for {
			for i := range data {
				data[len(data)-1-i] = byte(r.word() >> 32)
			}
			if n%8 != 0 {
				data[0] &= (1 << (n % 8)) - 1
			}
			if m.SetBytes(data).Cmp(room) <= 0 {
				break
			}
		}
		m.Add(m, floor)
	}
	if m.Cmp(below) <= 0 && (m.Cmp(above) > 0 || r.word()>>63 != 0) {
		return m.Sub(center, m)
	}
	return m.Add(center, m)
}
