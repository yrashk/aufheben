package hegel

// --- OneOf generator ---

// oneOfGenerator generates a value from one of the given generators.
type oneOfGenerator[T any] struct {
	generators []Generator[T]
}

func (g *oneOfGenerator[T]) draw(tc TestCase) (T, error) {
	idx := tc.native().integer(0, int64(len(g.generators)-1), false)
	return draw(tc, g.generators[idx])
}

// OneOf returns a Generator that produces values from one of the given generators.
//
// Requires at least 1 generator.
func OneOf[T any](generators ...Generator[T]) Generator[T] {
	if len(generators) == 0 {
		panic("OneOf requires at least one generator")
	}
	gens := make([]Generator[T], len(generators))
	copy(gens, generators)
	return &oneOfGenerator[T]{generators: gens}
}

// Optional returns a Generator that produces either nil (as *T) or a value from element.
func Optional[T any](element Generator[T]) Generator[*T] {
	return &optionalGenerator[T]{inner: element}
}

// optionalGenerator generates either nil or a value from inner.
type optionalGenerator[T any] struct {
	inner Generator[T]
}

func (g *optionalGenerator[T]) draw(tc TestCase) (*T, error) {
	idx := tc.native().integer(0, 1, false)
	if idx == 0 {
		return nil, nil
	}
	v, err := draw(tc, g.inner)
	if err != nil {
		return nil, err
	}
	return &v, nil
}
