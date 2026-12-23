# More examples

## Shrink and replay a counterexample

Change the divisor to eight and use nonnegative inputs. The smallest
counterexample is 2 because its square is 4. This second test passes
only if the runner finds 2, reproduces the failure from the saved
blob and stops reproducing it when the divisor returns to four.

```blood
fn divisible_by_eight(x: i64) -> Verdict {
    if x%2 != 0 { return .Reject }
    if (x*x)%8 == 0 { return .Pass }
    .Fail
}

test "shrink and replay a square counterexample" {
    let integers = Integers { low: 0, high: 255 }
    let result = integers.check(Settings { seed: 42, budget: 128 }, divisible_by_eight)
    let .Some(report) = result else {
        assert false
        return
    }
    assert report.status == .Fail
    let last = report.trace[report.trace.len()-1]
    assert last.phase == .Final && last.draw == 2
    assert integers.replay(report.blob, divisible_by_eight).is_some()
    // Use the same recording to check whether the correction removes the failure.
    let repaired = integers.replay(report.blob) { x =>
        if (x*x)%4 == 0 { Verdict.Pass } else { Verdict.Fail }
    }
    assert repaired.is_none()
}
```

## Generate bytes and Unicode text

`Sized.prepare` builds a reusable alphabet and edge cases. Text lengths count
Unicode scalars. For example, a rocket occupies one position in this draw.

```blood
test "text length counts Unicode scalars" {
    let spec = Sized { minimum: 1, maximum: 8, low: 1, high: 0, include: "β🚀" }
    let .Some(g) = spec.prepare() else {
        assert false
        return
    }
    let root = Stream.new(42)
    let stream = root.child(false)
    let value = g.draw(mut stream)
    let text = as_text(value)
    assert std.text.char_count(text) == value.len()
}
```

The empty range `low: 1, high: 0` restricts the alphabet to the included
characters. Omitting both bounds allows every Unicode scalar except explicit
exclusions. Set `bytes_only: true` to draw bytes instead. Both modes return
a vector of unsigned 32-bit values. Use `g.blob(value)` and `g.replay(blob)`
to round-trip a single choice. The current size limit is 1,024 bytes or
scalars. Shrinking sized choices remains open.

## Shrink a variable-length list

`Series.check_list` accepts a predicate on the complete vector. Here a
sum of 14 needs at least three elements, because each can contribute at
most six. From the initial failure [6, 2, 6, 4], Blood removes an element
and transfers weight to the right to reach [2, 6, 6].

```blood
test "a sum larger than two elements shrinks by moving weight right" {
    let g = Series { kind: .List, high: 6, maximum: 4 }
    let result = g.check_list(Settings { seed: 0, budget: 32 }) { xs =>
        let total: i64 = 0
        for x in xs { total = total+x }
        if total >= 14 { Verdict.Fail } else { Verdict.Pass }
    }
    let .Some(r) = result else { assert false
        return }
    assert r.trace.len() == 173
    assert r.trace[172].draws == [2,6,6]
}
```

The worker also accepts an inclusive `fail_at` through `fail_through` sum
window. Shrinking supports a lower element bound of zero, an upper bound
through 2⁶¹ and variable lengths up to 1,024. The fixed-length case
supports pairs. Negative ranges, other fixed lengths and replay for
other series kinds remain open. The [native tests](../list_shrink_tests.blood)
check the example above, a repaired predicate, forced minimum lengths and
a continuation that runs out of choices.

## Shrink a fixed pair

`Series.check_pair` draws two integers from zero through a shared upper
bound of at most 2⁶¹. The callback sees the complete list. For example,
the first failing pair below is [6, 5]. Shrinking reduces it to [0, 7].

```blood
test "sum below seven" {
    let g = Series { kind: .List, high: 9, minimum: 2, maximum: 2 }
    let result = g.check_pair(Settings { seed: 8802065995614469676, budget: 3 }) { xs =>
        if xs[0]+xs[1] >= 7 { Verdict.Fail } else { Verdict.Pass }
    }
    let .Some(r) = result else { assert false
        return }
    assert r.status == .Fail
    assert r.trace[r.trace.len()-1].draws == [0,7]
}
```

The [native tests](../fixed_pair_tests.blood) check the probe order from F218,
replay with a changed threshold, cached failures and the 500-improvement
limit. A deletion with one choice left records that choice and interrupts
before calling the predicate.

## Generate and shrink counted sequences

`Counted.check` takes a predicate on the count. The callback trace records
that count followed by the generated elements. A sized sequence of three
elements with a maximum count of ten gives each element a range of zero
through three. Here the minimum failing count is three.

```blood
test "shrink a counted sequence to three elements" {
    let g = Counted { low: 0, high: 10, sized: true }
    let result = g.check(Settings { seed: 42, budget: 80 }) { count =>
        if count >= 3 { Verdict.Fail } else { Verdict.Pass }
    }
    let .Some(report) = result else {
        assert false
        return
    }
    assert report.status == .Fail
    assert report.trace[report.trace.len()-1].draws == [3,0,0,0]
}
```

[Native tests](../counted_tests.blood) check all eleven possible minima for
this maximum with and without dependent bounds. Generation starts at
zero and supports maxima through 1,024. Shrinking a positive minimum
currently requires a maximum of ten or less. With a higher maximum the
reducer supports a failing count of zero.

The difference between generation and replay matters at seed 4, budget
11, maximum 2 and `sized: true`. Copying a 2 into the count of `[1,2]`
tightens the bound to one. Generation repairs the element and draws a
new one, yielding `[2,1,0]`. Replaying an explicit `[2,2,0]` fails
validation.

## Independent child streams

A fork creates a child with its own cursor. The root is stream zero. Children
are numbered in creation order. The predicate receives the draws in call
order as arbitrary-precision integers, with flags represented by zero and one.

```blood
test "an integer in a child stream" {
    let plan = BranchPlan { shrink: true, steps: [
        BranchStep { op: .Fork, source: 0 },
        BranchStep { op: .Integer, source: 1, low: whole(0), high: whole(100) },
    ] }
    let result = plan.check(Settings { seed: 42, budget: 80 }) { xs =>
        if xs[0].sub(whole(17)).is_neg() { Verdict.Pass } else { Verdict.Fail }
    }
    let .Some(report) = result else {
        assert false
        return
    }
    assert report.status == .Fail
    assert report.trace[report.trace.len()-1].draws[0] == whole(17)
}
```

The [native tests](../branches_tests.blood) also replay the reduced failure
with a changed predicate. Shrinking covers a chain ending in one
integer, two integers in a shared child, and one integer in each of two
siblings. More general interleavings support generation and replay.
For two draws the maximum interval width per axis is 2⁶⁰. A shared child
requires matching bounds or two nonnegative ranges starting at zero.
The short-block encoder covers tapes through 4,096 bytes. Exact compression
outside that range is unverified.

### Shrinking pairs

Two draws with the same failure predicate can reduce to different answers
depending on the stream structure. At seed 42 with a budget of 32, fail
when the sum of two integers from 0 through 100 reaches 17. In one child
the final draws are `[0,17]`. With two siblings drawn in reverse creation
order the final draws are `[17,0]`. In the [native test](../branches_tests.blood)
the traces include 46 and 82 interrupted attempts respectively. Each
replay passes after raising the threshold by one.

## Generate and replay binary trees

`Trees.check` draws a signed integer leaf or two child trees. A completed
tree stores nodes in postorder, so each child index precedes its parent
and the root comes last. The example below fails for the first pair,
replays its original tape, and checks a changed predicate against it.

```blood
fn more_than_one_leaf(tree: BinaryTree) -> Verdict {
    if tree.nodes.len() > 1 { return .Fail }
    .Pass
}

test "save and replay an unshrunk binary tree" {
    let trees = Trees { depth: 4, leaves: 7, low: -3, high: 4 }
    let .Some(report) = trees.check(Settings { seed: 42, budget: 16 },more_than_one_leaf) else {
        assert false
        return
    }
    assert report.status == .Fail && report.trace.len() == 2
    let .Some(event) = trees.replay(report.blob,more_than_one_leaf) else {
        assert false
        return
    }
    assert event.tree.nodes == report.trace[1].tree.nodes
    assert event.tree.nodes[0].value == -2 && event.tree.nodes[1].value == 3
    let repaired = trees.replay(report.blob) { tree =>
        if tree.nodes.len() > 3 { Verdict.Fail } else { Verdict.Pass }
    }
    assert repaired.is_none()
}
```

The [native tests](../tree_tests.blood) also check copied subtree spans after
retries. Blood accepts depths 0 through 64 and leaf budgets 1 through
1,024. Tree failures preserve the first failing draw. Tree shrinking
remains open.

## Structured draws

`Shape.generate` combines tuples, branches, sequences and binary trees.
Primitive fields can draw integers, booleans, constants, samples or affine
maps. A repeated integer choice can move between fields even when the
fields apply different transformations. This example checks the result of
each map against its own raw choice.

```blood
test "each affinefield maps its own copied raw integer" {
    let record = Shape { kind: .Tuple, parts: [
        Shape { kind: .Affine, low: 0, high: 100, scale: 3 },
        Shape { kind: .Affine, low: 0, high: 100, scale: -2, offset: 1 },
    ] }
    let .Some(r) = record.generate(Settings { seed: 1, budget: 48 }) else {
        assert false
        return
    }
    for event in r.trace {
        let .Number(x) = event.draw.items[0].atom else { assert false
            return }
        let .Number(y) = event.draw.items[1].atom else { assert false
            return }
        assert x == 3*event.choices[0].value
        assert y == 1-2*event.choices[1].value
    }
}
```

Use `.Unique` for distinct integers in draw order or `.Set` for the same
generation rules with sorted wire output. Duplicate attempts still appear
in the choices. The [native tests](../composition_tests.blood) check adjacent
integers near 2⁶⁰ and trace three paths to the same value.

## Generate and replay addresses and UUIDs

`Addresses.generate` returns one `AddressEvent` per callback. Each event
exposes the projected string in `draw` and the original constrained choices
in `fields`. Use `blob()` to save these choices and `replay` to apply the
same generator to them.

```blood
let net = Addresses { kind: .IPv4, base: .Some(0xc0000200), prefix: 24 }
let .Some(events) = net.generate(Settings { seed: 42, budget: 16 }) else {
    assert false
    return
}
assert events[0].draw == "192.0.2.0"
let .Some(saved) = net.replay(events[1].blob()) else {
    assert false
    return
}
assert saved.draw == events[1].draw
```

Supply an aligned network base and prefix from 0 through 32 for a single
bounded IPv4 draw. Omit both for general IPv4 addresses. With `kind: .IPv6`,
set `mixed: true` to select IPv4 or IPv6 before drawing an address. IPv4
uses dotted decimal. IPv6 and UUIDs use 32 lowercase hex digits.

For `kind: .UUID`, a version from 1 through 5 sets version and variant bits
after sampling. The default version 0 maps the all-zero word pair to one.
With version 0 and `allow_nil: true`, a separate Boolean can produce the nil
UUID without consuming either word. The tape preserves the original choices.

`WideIntegers.tuples(settings,2)` draws a pair with identical integer bounds.
Each position gets its own span, so Hegel can copy between them after the
first ten callbacks. Both UUID words belong to one generator and remain
independent of this copy step. The worker supports homogeneous wide tuple
generation. Address and UUID failure tapes support replay. Shrinking these
generators remains open.

## Generate and replay floating-point values

`Floats.domain()` turns optional endpoints into an inclusive interval. Set
`low_open` or `high_open` to step inward by one representable value at the
selected width. Both endpoints must be exactly representable at that width.
An invalid or empty interval returns `.None`.

```blood
let spec = Floats { width: 32, low: .Some(0.0), high: .Some(1.0), low_open: true }
let .Some(domain) = spec.domain() else {
    assert false
    return
}
let .Some(trials) = domain.generate(Settings { seed: 42, budget: 16 }) else {
    assert false
    return
}
let .Some(saved) = domain.replay(trials[1].blob()) else {
    assert false
    return
}
assert saved.raw.to_bits() == trials[1].raw.to_bits()
assert saved.value > 0.0 && saved.value <= 1.0
```

The tape stores `raw`, the complete binary64 choice. `value` is the
public draw, including any binary32 rounding or overflow projection.
The default width is 64. Without bounds the generator also samples
infinities and NaNs. Compare bit patterns to distinguish the two zeros
and preserve NaN payloads. The worker renders each draw as 16 hex digits.

## Why can a shorter list be harder to save?

A recorder saves 93 signed readings. A second property reads just the first
50, so its recording needs a new compression table. One header code would
take eight bits. DEFLATE allows seven here. Blood splits a shorter code and
redistributes the lengths to keep the header valid.

The regression keeps 36 of those 50 readings. Run it from this directory.

```sh
blood test -k 'limited header'
```

The test checks every byte, including the header. A successful round trip
alone could miss two encoders choosing different representations.

## How far back can a recording copy?

Imagine writing the eleven letters `ABCDEFGHIJK` twice, with the second
copy starting 4,050 bytes after the first. The entire recording, including
the integer header, takes 4,096 bytes before compression. The writer can
replace the second occurrence with a pointer back to the first.

Run this check from the package directory.

```sh
blood test -k distant
```

The [test](../branches_tests.blood) opens a recording saved by the pinned
Rust writer. It checks both the decoded length and the exact saved string.
Try replacing the last assertion with `assert payload(scalar_envelope(raw)) == Option.Some(raw)`.
That weaker test also passes when the writer chooses different bytes.
