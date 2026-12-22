package hegel

import (
	_ "embed"
	"encoding/base64"
	"encoding/json"
	"errors"
	"math"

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
	var intervals scalarRanges
	if !binary {
		if alphabet == nil {
			intervals = scalarRanges{{0, 0xd7ff}, {0xe000, utf8.MaxRune}}
		} else {
			for _, cp := range *alphabet {
				intervals = append(intervals, [2]rune{cp, cp})
			}
			intervals = intervals.merged()
		}
	}
	return tc.sampleSized(binary, a, b, intervals)
}

func (tc *testCase) sampleSized(binary bool, a, b int, intervals scalarRanges) (string, error) {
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
	count := intervals.below(utf8.MaxRune + 1)
	first, stop := intervals.below('0'), min(count, intervals.below('Z')+1)
	scalar := func(i int) rune {
		if i < stop-first {
			i += first
		} else if i < stop {
			i = stop - 1 - i
		}
		for _, pair := range intervals {
			width := int(pair[1] - pair[0] + 1)
			if i < width {
				return pair[0] + rune(i)
			}
			i -= width
		}
		panic("invalid scalar index")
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
		if count == 0 {
			if a > 0 {
				return "", errors.New("empty alphabet requires minimum zero")
			}
			return "", nil
		}
		constraints["intervals"] = intervals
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
			if strings.IndexFunc(s, func(c rune) bool { return !intervals.contains(c) }) >= 0 {
				continue
			}
			pool = append(pool, s)
		}
	}
	var raw string
	switch {
	case len(tc.nodes) < len(tc.prefix):
		x := tc.prefix[len(tc.nodes)]
		raw = pool[0]
		if binary {
			if data, ok := rawBytes(x); ok && len(data) >= a && len(data) <= b {
				raw = string(data)
			}
		} else if s, ok := x.(string); ok {
			n := utf8.RuneCountInString(s)
			if n >= a && n <= b && strings.IndexFunc(s, func(c rune) bool { return !intervals.contains(c) }) < 0 {
				raw = s
			}
		}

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
		n := count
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
