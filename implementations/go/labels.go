package hegel

import (
	"hash/maphash"
	"reflect"
)

var labelSeed = maphash.MakeSeed()

func labelFor[T any](g Generator[T]) label {
	if _, ok := g.(subtreeGenerator[T]); ok {
		return labelFromName("tree")
	}
	var h maphash.Hash
	h.SetSeed(labelSeed)
	maphash.WriteComparable(&h, reflect.TypeOf(g))
	return label(h.Sum64())
}

func labelFromName(name string) label {
	return label(maphash.String(labelSeed, name))
}
