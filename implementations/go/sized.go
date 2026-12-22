package hegel

import (
	_ "embed"
	"encoding/base64"
	"encoding/json"
	"errors"
	"math"
	"slices"
	"strings"
	"unicode/utf8"
)

// Hegel GLOBAL_CONSTANTS_STRINGS. See LICENSE.hegel.
//
//go:embed strings.json
var constantStrings []byte
var stringPool []string

func init() {
	if err := json.Unmarshal(constantStrings, &stringPool); err != nil {
		panic(err)
	}
}

// TextGenerator configures bounds in Unicode scalar values.
type TextGenerator struct {
	minSize, maxSize int
	hasMax           bool
	alphabet         *string
}

func Text() TextGenerator                                   { return TextGenerator{} }
func (g TextGenerator) MinSize(n int) TextGenerator         { g.minSize = n; return g }
func (g TextGenerator) MaxSize(n int) TextGenerator         { g.maxSize = n; g.hasMax = true; return g }
func (g TextGenerator) Alphabet(chars string) TextGenerator { g.alphabet = &chars; return g }
func (g TextGenerator) draw(tc TestCase) (string, error) {
	b := math.MaxInt
	if g.hasMax {
		b = g.maxSize
	}
	x, err := tc.native().sized(false, g.minSize, b, g.alphabet)
	return x, err
}
func Binary(a, b int) Generator[[]byte] {
	if b < 0 {
		b = math.MaxInt
	}
	return genFunc[[]byte](func(tc TestCase) ([]byte, error) {
		s, e := tc.native().sized(true, a, b, nil)
		return []byte(s), e
	})
}
func (tc *testCase) sized(binary bool, a, b int, alphabet *string) (string, error) {
	if a < 0 || b < a {
		return "", errors.New("invalid size bounds")
	}
	r := tc.rng
	constraints := object{"min_size": a, "max_size": b}
	length := func() int {
		if a == b {
			return a
		}
		u := r.unit()
		if u == 0 {
			return b
		}
		return min(b, a+int(math.Log(u)/math.Log(probability(a, b))))
	}
	var order []rune
	scalar := func(i int) rune {
		if order != nil {
			return order[i]
		}
		switch {
		case i < 43:
			return rune(48 + i)
		case i < 91:
			return rune(90 - i)
		case i < 0xd800:
			return rune(i)
		}
		return rune(i + 0x800)
	}
	kind := "string"
	var pool []string
	if binary {
		kind = "bytes"
		pool = append(pool, strings.Repeat("\x00", a))
		if a == 0 && b > 0 {
			pool = append(pool, "\x00")
		}
		if a <= 1 && b >= 1 {
			pool = append(pool, "\xff")
		}
	} else {
		if alphabet == nil {
			constraints["intervals"] = [][]int{{0, 0xd7ff}, {0xe000, 0x10ffff}}
		} else {
			chars := []rune(*alphabet)
			slices.Sort(chars)
			chars = slices.Compact(chars)
			if len(chars) == 0 {
				if a > 0 {
					return "", errors.New("empty alphabet requires minimum zero")
				}
				return "", nil
			}
			var intervals [][2]rune
			for _, x := range chars {
				if n := len(intervals); n > 0 && intervals[n-1][1]+1 == x {
					intervals[n-1][1] = x
				} else {
					intervals = append(intervals, [2]rune{x, x})
				}
			}
			constraints["intervals"] = intervals
			first, _ := slices.BinarySearch(chars, '0')
			stop, _ := slices.BinarySearch(chars, 'Z')
			stop = min(len(chars), stop+1)
			order = append(order, chars[first:stop]...)
			for i := first - 1; i >= 0; i-- {
				order = append(order, chars[i])
			}
			order = append(order, chars[stop:]...)
		}
		simplest := string(scalar(0))
		pool = append(pool, strings.Repeat(simplest, a))
		if a == 0 && b > 0 {
			pool = append(pool, "")
		}
		for n := 1; n <= 2; n++ {
			if a <= n && b >= n {
				pool = append(pool, strings.Repeat(simplest, n))
			}
		}
		for _, s := range stringPool {
			if n := utf8.RuneCountInString(s); n < a || n > b {
				continue
			}
			if alphabet != nil && strings.IndexFunc(s, func(c rune) bool { return !strings.ContainsRune(*alphabet, c) }) >= 0 {
				continue
			}
			pool = append(pool, s)
		}
	}
	var raw string
	switch {
	case r == nil:
		raw = pool[0]
	case r.unit() < min(.5, .01*float64(len(pool))):
		raw = pool[r.index(len(pool))]
	case binary:
		data := make([]byte, length())
		for i := range data {
			data[i] = byte(r.word() >> 32)
		}
		raw = string(data)
	default:
		n := len(order)
		if order == nil {
			n = 0x110000 - 0x800
		}
		subset := make([]rune, 1+r.index(min(10, n)))
		for i := range subset {
			var j int
			if n <= 256 {
				j = r.index(n)
			} else if r.unit() < .2 {
				j = 256 + r.index(n-256)
			} else {
				j = r.index(256)
			}
			subset[i] = scalar(j)
		}
		var b strings.Builder
		for range length() {
			b.WriteRune(subset[r.index(len(subset))])
		}
		raw = b.String()
	}
	var value any = raw
	if binary {
		value = []string{"bytes", base64.StdEncoding.EncodeToString([]byte(raw))}
	}
	tc.nodes = append(tc.nodes, node{kind, value, false, constraints})
	return raw, nil
}
