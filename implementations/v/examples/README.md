# More examples

## Binary and Unicode values

`Sized.prepare` builds a reusable generator. Text values use UTF-8 and
lengths count Unicode scalars. Set `bytes_only: true` for arbitrary bytes.
Use `low` and `high` for the base code point range. A reversed range
starts with no characters, so `include` supplies the entire alphabet.
For example, the following check accepts only strings of one or two
characters and replays each value from its serialized choice.

```v
g := hegel.Sized{minimum: 1, maximum: 2, low: 1, high: 0, include: 'β🚀'}.prepare()!
for value in g.generate(hegel.Settings{seed: 42, budget: 32})! {
    assert value.bytestr().runes().len in [1, 2]
    assert g.replay(g.blob(value)!)! == value
}
```

An empty alphabet draws the empty string once with no choice. A fixed
zero length with a nonempty alphabet still consumes one typed choice.

## Limits

The standard integer API uses signed 64-bit bounds and unsigned 64-bit seeds.
Affine results must fit the signed range. Shrinking requires a span
of at most `max_i64 - 5`. Scalar tape replay accepts raw and zlib
envelopes. Exact compression for all short payloads is unverified.
Sized generation and single-value replay support up to 1,024 bytes or
Unicode scalars. Sized shrinking remains unsupported.
Series and nested shapes support generation and copy attempts.
Tree shrinking, float shrinking, wider shrink
spans and database behavior remain open.

Scalar and sized replay read the first choice and validate the structure
of all declared trailing records, including nested clones up to depth
100. A legacy 128-bit integer is accepted when it fits exactly in signed
64 bits. Unused text is length-checked as a sequence of 32-bit words.
A text draw also checks Unicode scalar validity and the alphabet.
Re-encoding a scalar replay emits only the consumed choice.

## Wide failure tapes

`WideIntegers.check` can shrink intervals of width at most 2⁶³ − 6.
The size limit applies to the complete decoded tape, currently 64 KiB.
The property receives the original big integers, including during
shrink attempts. This example rejects odd offsets and finds the first
even failure.

```v
import hegel
import math.big

fn main() {
    pivot := big.one_int.left_shift(1024)
    g := hegel.WideIntegers{ low: pivot, high: pivot + big.integer_from_int(256) }
    property := fn [pivot] (x big.Integer) hegel.Verdict {
        d := x - pivot
        if d % big.integer_from_int(2) != big.zero_int { return .reject }
        if d >= big.integer_from_int(17) { return .fail }
        return .pass
    }
    r := g.check(hegel.Settings{ seed: 42, budget: 64 }, property)!
    assert g.inspect(r.blob)! == pivot + big.integer_from_int(18)
}
```

`WideIntegers.inspect(blob)` reads the first integer and checks both
bounds. `WideIntegers.replay(blob, fails)` also requires the callback
to fail. `WideIntegers.blob(x)` writes the shortest signed little-endian
representation. A single variable-width integer uses ten bytes of tape
headers. Both raw and zlib envelopes are accepted. The [native tests](../hegel/wide_test.v)
cover lengths crossing 255 bytes, redundant sign extension and truncated
records.

For example, replay a negative value whose magnitude occupies 4,096 bits.

```v
import hegel
import math.big

fn main() {
    edge := big.one_int.left_shift(4095)
    g := hegel.WideIntegers{ low: edge.neg(), high: edge }
    blob := g.blob(edge.neg())!
    negative := fn (x big.Integer) bool { return x < big.zero_int }
    assert g.replay(blob, negative)! == edge.neg()
    assert g.inspect(blob)! == edge.neg()
}
```

## Child streams

A `BranchPlan` numbers children from one in creation order. Its property
receives integers and Booleans in draw order. Here the callback fails for
values at least 17. The runner shrinks the nested choice and independently
replays the resulting failure tape.

```v
import hegel
import math.big

fn main() {
    bounds := hegel.WideIntegers{ low: big.zero_int, high: big.integer_from_int(100) }
    plan := hegel.BranchPlan{
        steps: [
            hegel.BranchStep{ op: .branch },
            hegel.BranchStep{ op: .branch, source: 1 },
            hegel.BranchStep{ op: .integer, source: 2, bounds: bounds },
        ]
        shrink: true
    }
    property := fn (xs []hegel.BranchValue) hegel.Verdict {
        if (xs[0] as big.Integer) >= big.integer_from_int(17) { return .fail }
        return .pass
    }
    run := plan.check(hegel.Settings{ seed: 5, budget: 80 }, property)!
    replay := plan.replay(run.blob, property)!
    assert (replay.trace[0].draws[0] as big.Integer) == big.integer_from_int(17)
}
```

Generation and replay support fixed schedules with nested children and
interleaved draws. Each stream may consume a prefix of its saved choices.
With `shrink: true`, a chain can end with a single integer spanning
at most 2⁶³ − 6, or two integers with the same bounds. Two nonnegative
ranges starting at zero may have different upper bounds. Two siblings
can also draw one integer each in either order, with independent bounds.
Each range in a two-draw reduction can span up to 2⁶⁰. Mixed Boolean
and integer reductions and arbitrary branching remain open.

## Nested generators

`Shape.generate` composes tuples, branches and variable-length sequences
from integer, affine, Boolean, sample and constant generators. A unique
list preserves insertion order. A set is sorted for wire comparisons.
Both use integer elements and retry duplicate choices.

Use `hegel.Shape{ kind: .boolean, probability: 0.25 }` for a biased
Boolean inside a tuple. The default probability is 0.5. Probabilities
zero and one force the outcome and leave the next random word untouched.
The callback keeps the nesting while `trial.choices` records the leaves
in draw order.

```v
import hegel

fn main() {
    item := hegel.Shape{ kind: .integer, low: 1, high: 6 }
    pair := hegel.Shape{ kind: .tuple, parts: [item, item] }
    rolls := hegel.Shape{ kind: .sequence, parts: [pair], minimum: 2, maximum: 5 }
    r := rolls.generate(hegel.Settings{ seed: 42, budget: 48 })!
    for trial in r.trace {
        assert trial.draw.items.len in 2 .. 6
        assert trial.draw.items.all(it.items.len == 2)
    }
}
```

Use an unsigned interval to draw a pair of full-width words. After
ten callbacks a copy can repeat either word inside the tuple.

```v
import hegel

fn main() {
    field := hegel.Shape{ unsigned: hegel.Unsigned{ high: max_u64 } }
    pair := hegel.Shape{ kind: .tuple, parts: [field, field] }
    report := pair.generate(hegel.Settings{ seed: 1468201, budget: 12 })!
    assert report.trace[10].draw.items.all((it.atom as u64) == 1205957)
}
```

Read the raw bounds and value through `trial.choices[i].unsigned`.
This API exposes generation and interruptions with up to 100 nested
levels and 1,024 elements per sequence. Unsigned integer leaves work
in tuples, branches and sequences. Unique lists and sets use signed
64-bit integers.

For generation with raw choices, use `AddressGenerator`. This property
checks a UUID invariant across 128 trials, including the minimal draw.

```v
import hegel

fn main() {
    g := hegel.AddressGenerator{kind: .uuid, version: 4}
    for trial in g.generate(hegel.Settings{seed: 72, budget: 128})! {
        assert trial.value[12] == `4`
    }
}
```

Use `kind: .ipv6, mixed: true` for both IP versions. IPv4 results are
dotted decimal strings. IPv6 and UUID results are 32 hexadecimal digits.
Use `trial.blob()!` and `g.replay(blob)!` to repeat the consumed choices.
Shrinking IP addresses and UUIDs remains open.

## Floating-point choices

Keep the raw binary64 choice when replaying a binary32 property. The
public value may have rounded or overflowed to a different finite value.

```v
import hegel
import math.bits

fn main() {
    domain := hegel.Floats{width: 32}.domain()!
    for trial in domain.generate(hegel.Settings{seed: 1, budget: 64})! {
        blob := domain.blob(trial.raw)!
        again, _ := domain.replay(blob)!
        assert bits.f64_bits(again.value) == bits.f64_bits(trial.value)
    }
}
```

Comparing bits distinguishes the signed zeros and preserves NaN payloads.

## Recursive binary trees

`Shape{kind: .tree, depth: 8, leaves: 16, low: -5, high: 5}` generates
an integer leaf or a pair of subtrees. Depth and leaf limits are independent.
To repeat a generated trial, keep all its choices, including those from
discarded attempts.

```v
import hegel

fn main() {
    g := hegel.Shape{kind: .tree, depth: 8, leaves: 16, low: -5, high: 5}
    for trial in g.generate(hegel.Settings{seed: 4, budget: 32})!.trace {
        if trial.interrupted { continue }
        replay := g.replay_tree(hegel.encode(trial.choices)!)!
        assert replay.draw == trial.draw
        assert replay.choices == trial.choices
    }
}
```

The generator accepts depth 0 through 100, one through 4,096 leaves and
signed 64-bit integer bounds. Replay uses the common 65,536-byte tape limit.

## How far apart are the two copies?

A single integer contains the letters `ABCDEFGHIJK` twice, with a long
run of zeros in between. The second copy starts 4,050 bytes after the
first. The recording can point back to those eleven letters instead of
storing them twice.

Save as `build/distance.v` and run `v -cc tcc run build/distance.v`.

```v
import hegel
import math.big

fn main() {
    saved := 'AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW'
    g := hegel.WideIntegers{ low: big.zero_int, high: big.one_int.left_shift(32681) }
    x := g.inspect(saved)!
    base := big.one_int.left_shift(88)
    println(x % base)
    println(x.right_shift(4050 * 8) % base)
    assert g.blob(x)! == saved
}
```

The remainder keeps eleven bytes. Both lines print `91020243411355680035258945`, the little-endian value of those letters. Change 4,050 to 4,051 to see the two numbers diverge.
The final assertion checks that saving the original choice reproduces the exact recording.
