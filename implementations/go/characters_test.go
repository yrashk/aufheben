package hegel

import "testing"

func TestScalarFilters(t *testing.T) {
	Test(t, func(ht *T) {
		if Draw[string](ht, Characters().MaxCodepoint(0)) != "\x00" {
			panic("zero upper bound lost")
		}
		g := Characters().MinCodepoint('a').MaxCodepoint('b').IncludeCharacters("😀").ExcludeCharacters("b")
		if s := Draw[string](ht, g); s != "a" && s != "😀" {
			panic("unexpected character")
		}
	}, WithTestCases(100))
	for _, g := range []CharactersGenerator{
		Characters().Codec("ascii").IncludeCharacters("😀"),
		Characters().IncludeCharacters("a").ExcludeCharacters("a"),
	} {
		if _, err := g.draw(&testCase{}); err == nil {
			t.Error("accepted invalid filter")
		}
	}
}
