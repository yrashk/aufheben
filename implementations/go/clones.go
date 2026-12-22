package hegel

// Clone creates a child stream for use within the current callback. Child
// draws consume their own entropy while inheriting the parent's weights.
func Clone(parent TestCase) TestCase {
	tc := parent.native()
	if tc.depth >= 100 {
		tc.abort(errAssume)
	}
	pos := len(tc.nodes)
	var prefix []any
	if tc.partialClone && pos >= len(tc.prefix) {
		tc.abort(errAssume)
	}
	if pos < len(tc.prefix) {
		record, ok := tc.prefix[pos].(cloneRecord)
		if !ok {
			tc.abort(errAssume)
		}
		prefix = record.children
	}
	var rng *stream
	if tc.rng != nil {
		r := tc.rng
		rng = &stream{s: [4]uint64{r.word(), r.word(), r.word(), r.word()}, ints: r.ints, floats: r.floats}
	}
	child := newCase(rng, prefix)
	child.depth = tc.depth + 1
	child.partialClone = tc.partialClone
	child.childSpans = []any{}
	if tc.children == nil {
		tc.children = make(map[int]*testCase)
	}
	if pos == 1 && tc.children[0] != nil && len(tc.children[0].nodes) > 0 {
		tc.interleaved = true
	}
	tc.children[pos] = child
	tc.nodes = append(tc.nodes, node{Kind: "clone"})
	return child
}

// Materialize nodes only after the callback. Siblings may be revisited
// in any order, even after the parent has made additional draws.
func (tc *testCase) collectChildren() {
	for i, child := range tc.children {
		child.collectChildren()
		tc.nodes[i].Value = child.nodes
		tc.nodes[i].Constraints = object{"spans": child.childSpans}
	}
}

// The portable protocol uses the pinned frontend's primitive and direct
// draw span labels. Positions are relative to the stream owning the draw.
var streamLabels = map[string][2]string{
	"int":     {"12151622342271564127", "4292566895643532246"},
	"boolean": {"11831254163728645249", "14264759746430117512"},
}

func (tc *testCase) streamSteps(p object, draws *[]any) {
	streams := []*testCase{tc}
	for _, raw := range p["steps"].([]any) {
		step := raw.([]any)
		op := step[0].(string)
		owner := streams[step[1].(int64)]
		if op == "clone" {
			streams = append(streams, Clone(owner).native())
			continue
		}
		start := len(owner.nodes)
		primitive := object{"kind": op}
		switch op {
		case "int":
			lo, hi := p["lo"], p["hi"]
			if len(step) == 4 {
				lo, hi = step[2], step[3]
			}
			primitive = object{"kind": "integer", "lo": lo, "hi": hi}
		case "boolean":
		default:
			panic("unsupported stream operation")
		}
		if owner.partialClone && start >= len(owner.prefix) {
			// An interrupted primitive still closes both zero-length spans.
			owner.recordStreamSpans(op, start)
			owner.abort(errAssume)
		}
		*draws = append(*draws, owner.draw(primitive))
		if owner.depth > 0 {
			owner.recordStreamSpans(op, start)
		}
	}
}

func (tc *testCase) recordStreamSpans(op string, start int) {
	for _, label := range streamLabels[op] {
		tc.childSpans = append(tc.childSpans, []any{label, start, len(tc.nodes), false})
	}
}

func confirmStreams(p object, trace []object, tape []any) ([]object, object) {
	encoded, err := blob(tape)
	if err != nil {
		panic(err)
	}
	for i := 0; i < 5; i++ {
		phase := "unreported"
		if i == 4 {
			phase = "final"
		}
		tc := newCase(nil, tape)
		e := tc.event(p, phase)
		if !tc.matches(tape) || e["verdict"] != "fail" {
			panic(errDidNotReproduce)
		}
		if phase == "unreported" {
			e["choice_nodes"] = nil
		}
		trace = append(trace, e)
	}
	return trace, object{"status": "fail", "draws": trace[len(trace)-1]["draws"], "blob": encoded}
}
