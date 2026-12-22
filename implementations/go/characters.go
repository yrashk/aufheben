package hegel

import (
	"errors"
	"slices"
	"strings"
	"unicode/utf8"
)

type CharactersGenerator struct {
	codec, include, exclude string
	lo, hi                  rune
}

func Characters() CharactersGenerator                                  { return CharactersGenerator{codec: "utf-8", hi: utf8.MaxRune} }
func (g CharactersGenerator) Codec(codec string) CharactersGenerator   { g.codec = codec; return g }
func (g CharactersGenerator) MinCodepoint(cp rune) CharactersGenerator { g.lo = cp; return g }
func (g CharactersGenerator) MaxCodepoint(cp rune) CharactersGenerator { g.hi = cp; return g }
func (g CharactersGenerator) IncludeCharacters(chars string) CharactersGenerator {
	g.include = chars
	return g
}
func (g CharactersGenerator) ExcludeCharacters(chars string) CharactersGenerator {
	g.exclude = chars
	return g
}

type scalarRanges [][2]rune

func (rs scalarRanges) merged() scalarRanges {
	slices.SortFunc(rs, func(a, b [2]rune) int { return int(a[0] - b[0]) })
	result := rs[:0]
	for _, pair := range rs {
		if n := len(result); n > 0 && result[n-1][1]+1 >= pair[0] {
			result[n-1][1] = max(result[n-1][1], pair[1])
		} else {
			result = append(result, pair)
		}
	}
	return result
}

func (rs scalarRanges) below(cp rune) int {
	total := 0
	for _, pair := range rs {
		total += int(max(0, min(cp, pair[1]+1)-pair[0]))
	}
	return total
}

func (rs scalarRanges) contains(cp rune) bool {
	for _, pair := range rs {
		if pair[0] <= cp && cp <= pair[1] {
			return true
		}
	}
	return false
}

func (g CharactersGenerator) draw(tc TestCase) (string, error) {
	limit, ok := map[string]rune{"ascii": 127, "latin-1": 255, "utf-8": utf8.MaxRune}[g.codec]
	if !ok || g.lo < 0 || g.hi > utf8.MaxRune || g.lo > g.hi {
		return "", errors.New("invalid codepoint bounds or codec")
	}
	excluded := []rune(g.exclude)
	slices.Sort(excluded)
	var parts scalarRanges
	add := func(a, b rune) {
		for _, cp := range excluded {
			if cp < a || cp > b {
				continue
			}
			if a < cp {
				parts = append(parts, [2]rune{a, cp - 1})
			}
			a = cp + 1
		}
		if a <= b {
			parts = append(parts, [2]rune{a, b})
		}
	}
	hi := min(limit, g.hi)
	add(g.lo, min(hi, 0xd7ff))
	add(max(g.lo, 0xe000), hi)
	for _, cp := range g.include {
		if cp > limit || strings.ContainsRune(g.exclude, cp) {
			return "", errors.New("invalid included character")
		}
		parts = append(parts, [2]rune{cp, cp})
	}
	return tc.native().sampleSized(false, 1, 1, parts.merged())
}
