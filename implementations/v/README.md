# Hegel in V

## Replay the smallest even failure

Reject odd values, then fail on accepted values of 17 or more. The test checks
the runner’s result and replays its blob.

[Build with V](#build-with-v)

```v
import hegel

fn property(x i64) hegel.Verdict {
    if x % 2 != 0 { return .reject }
    if x >= 17 { return .fail }
    return .pass
}

fn main() {
    g := hegel.Integers{low: 0, high: 255}
    r := g.check(hegel.Settings{seed: 7, budget: 128}, property)!
    assert r.status == .fail
    assert g.replay(r.blob, property)!.draws == [i64(18)]
}
```

### What to expect

An input of 17 is rejected before it can fail. The test expects the replay to
return 18.

---

## Build with V

This native subset uses V 0.5.3 (`c5e0272`) on Linux x86-64. The
[weekly.2026.50 compiler](https://github.com/vlang/v/releases/tag/weekly.2026.50)
includes TCC. The tested `v_linux.zip` had SHA-256
`4d0a715a2aaf048249138f030771e550102efe4525cb259ef71e5e2c3b7cad29`.

## Check and replay

Run from `implementations/v` with that release's `v` on PATH.

```sh
mkdir -p build
v -cc tcc -o build/worker .
v -cc tcc test .
build/worker ../../fixtures
```

Without an argument the worker reads one JSON request per line. With
the directory argument it matched 739 frozen runs, 25,261 callbacks
and 198 independent failure replays with no skipped histories.

The opening property rejects odd draws, then looks for an even
counterexample to the claim that every value is below 17. The
minimum is 18. The test suite repeats this check across 16 seeds and
changes the predicate to verify that the old failure no longer reproduces.

`Integers.inspect` returns the callback verdict even when a modified
predicate passes. `Integers.replay` requires a failure. The worker uses
`inspect` to let independent controls distinguish a changed verdict
from a broken decoder.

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

## Differential checks

From `properties` with hegeltest 0.6.1 and libhegel 0.53.8, the
following campaigns matched 256 scalar and 216 collection and dependent
programs. All 87 scalar failures replayed, with 87 passing controls.

```bash
w=../implementations/v/build/worker
python differential.py --family boolean --family weighted --family integer \
  --family wide --family threshold --family even --family mapped --family mapped-even \
  --cases 32 --seed 1452112 --vary-budget --out /tmp/v211.json --worker "$w"
python recheck.py /tmp/v211.json --replay-only --check-fixed --worker "$w"
python differential.py --family dependent --family list --family filter \
  --family flatmap --family permutation --family subsequence --family dict \
  --family flags --family palette --cases 24 --seed 1452113 --vary-budget \
  --out /tmp/v211series.json --worker "$w"
```

The sized campaign matched all 240 varied-budget programs. A separate
comparison matched 1,522 historical programs. The replay check matched
240 fresh and 320 historical failures, testing both tape envelopes and rejecting
missing choices wherever a choice was required.

```bash
python differential.py --family binary --family byte-lengths --family byte-plateau \
  --family text --family alphabet --family alphabet-order --family unicode \
  --family unicode-seams --family string-boundaries --family character-filters \
  --cases 24 --seed 1452122 --vary-budget --out /tmp/v212.json --worker "$w"
python report_matrix.py reports/{nim-strings,clojure-sized,rust-sized,haskell-sized-before}.json \
  --out /tmp/v212hist.json --worker v "$w"
python address_replay.py /tmp/v212.json --out /tmp/v212freshreplay.json --worker v "$w"
python address_replay.py reports/clojure-sized.json --out /tmp/v212replay.json --worker v "$w"
```

The initial scalar campaign had two discrepancies in wide ranges.
The reduced program used seed `4354685564938297413`, budget 31 and
bounds −2⁵⁹ through 2⁵⁹−1. On draw 21, the initial implementation
gave 16799532604653696 instead of 16799532604653694. Preserving
the last bits during exponential tail reduction fixed it. The native
tests retain this case and a separate missing factorial landmark.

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

## Narrow ranges crossing signed boundaries

For spans below 256 the worker draws from a sorted pool of endpoints,
special integers and nearby landmarks. An integer that appears in both
source lists counts once. At seed `2391376802752943262`, budget one,
the interval [2147483646, 2147483649] yielded 2147483647 before this
fix and 2147483648 in the reference. The extra copy of 2147483647
changed both the probability of using the pool and the index within it.
The corrected worker matched all 1,008 scalar histories at campaign seed
1452321, including 747 independent failure replays and changed predicates.
A second run at 1452351 matched 384 fresh boundary cases.

## List shrinking and replay

`Series.inspect_list` reads an integer list with at most 1,024 elements.
A fixed length consumes one integer per element. A variable length also
consumes a Boolean before each element and a final stop. The markers
below the minimum and at the maximum are forced. The worker evaluates
list sums with V's standard `math.big` so two signed 64-bit elements can
cross a signed boundary without wrapping.

`Counted.inspect` reads the count followed by up to 1,024 integers.
With `sized: true`, each element is bounded by zero and the upper count
limit divided by the actual count. The callback receives the count as
the first value. Both inspection methods expose a passing verdict after
a repair. `Series.replay_list` and `Counted.replay` require a failure.
Re-encoding the event keeps only the consumed choices. These checks
compare the decoded payload, so different compression is permitted.

`Series.check_list` takes a property over the complete list. Shrinking
supports variable lengths and fixed pairs with a zero lower bound
and an upper bound through `max_i64 / 2`. This example finds the
shortest list of threes or smaller integers whose sum reaches nine.

```v
import hegel

fn reaches_nine(xs []i64) hegel.Verdict {
    mut total := i64(0)
    for x in xs { total += x }
    return if total >= 9 { hegel.Verdict.fail } else { hegel.Verdict.pass }
}

fn main() {
    g := hegel.Series{kind: .list, high: 3, maximum: 4}
    r := g.check_list(hegel.Settings{seed: 42, budget: 128}, reaches_nine)!
    assert g.replay_list(r.blob, reaches_nine)!.draws == [i64(3), 3, 3]
}
```

The native tests change the property to require four elements and
verify that this blob then passes inspection and fails strict replay.

`Counted.check` generates the leading count and the elements it requests.
Its property takes just the count. Generation supports a zero lower
bound and a maximum up to 1,024. When zero passes, reduction of a
positive failure requires a maximum of ten or less.

```v
import hegel

fn main() {
    g := hegel.Counted{ high: 10, sized: true }
    r := g.check(hegel.Settings{ seed: 42, budget: 80 }, fn (n i64) hegel.Verdict {
        if n >= 3 { return .fail }
        return .pass
    })!
    assert r.trace.last().draws == [i64(3), 0, 0, 0]
}
```

From `properties/` with the pinned oracle, run

```bash
w=../implementations/v/build/worker
python list_replay.py --worker "$w" --ids v --record /tmp/v-list.json
python pair_replay.py reports/fixed-pair-wide.json --worker "$w"
python counted_replay.py reports/counted-replay.json --worker "$w"
python counted_replay.py reports/counted-replay-shrunk.json --worker "$w"
python recheck.py reports/{list-multiple-high-before,list-minima-before,ruby-list-minima-before,list-minima-multiple,list-minima-extra,list-extra-boundary,list-minima-seams,fixed-pair-wide,typescript-counted}.json \
  --replay-only --check-fixed --worker "$w"
```

The list comparison passed 117 checks including 55 failures and their
raised thresholds. The pair campaign checked 42 reproductions and 42
negative controls. Counted campaigns passed 1,799 and 975 checks.
The overlapping strict recheck tested 401 failures and 401 changed
predicates. Another 244 programs had no failure tape.

## Unsigned draws

Use `Unsigned.generate` with the second argument set to `true` for
dependent triples. The first two choices bound the third. With `false`,
each callback draws one unsigned integer.

```v
import hegel

fn main() {
    g := hegel.Unsigned{ low: u64(max_i64), high: max_u64 }
    for row in g.generate(hegel.Settings{ seed: 1, budget: 32 }, true)! {
        a, b, x := row[0].value, row[1].value, row[2].value
        assert (a <= x && x <= b) || (b <= x && x <= a)
    }
}
```

The native tests exercise 32 seeds across four intervals and compare
the signed and unsigned APIs on their common domain. Above the signed limit the worker can generate unfiltered programs
and use the wide API to shrink and replay scalar failures. Dependent
triple replay remains open.

## Larger scalar and dependent domains

`hegel.WideIntegers` takes two arbitrary-precision V `math.big.Integer`
bounds. It handles intervals crossing the signed 128-bit limits as well
as small spans far from zero.

```v
import hegel
import math.big

fn main() {
    pivot := big.one_int.left_shift(1024)
    g := hegel.WideIntegers{ low: pivot - big.one_int, high: pivot }
    for x in g.generate(hegel.Settings{ seed: 42, budget: 32 })! {
        assert x == pivot || x == pivot - big.one_int
    }
}
```

Call `g.dependent(settings)` for triples. Each row contains three
`WideChoice` records. The first two values bound the third, and each
record keeps its exact `low`, `high` and `value`. The worker selects this
path for unfiltered dependent draws beyond the machine-word domains.
The [native tests](hegel/wide_test.v) compare scalar and dependent
offsets after moving an interval from 2¹²⁹ to 2²⁰⁴⁸ on both sides of zero.
Dependent triples support generation only.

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
headers. Both raw and zlib envelopes are accepted. The [native tests](hegel/wide_test.v)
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

From `properties/`, run the following controls.

```sh
w=../implementations/v/build/worker
python scalar_replay.py --signed-boundary --worker "$w"
python scalar_replay.py --cases 32 --seed 1452466 --worker "$w"
python wide_replay.py --worker v "$w" --out /tmp/v-wide-replay.json
python recheck.py reports/signed-wide.json reports/wide-offset-before.json \
    reports/wide-residue-local.json reports/ocaml-block-before.json \
    --replay --check-fixed --exact-blob --worker "$w"
```

The first two runs matched 58 boundary cases and 1,548 generated tape
variants. The historical run matched 323 failure replays and 323 changed
predicates. It skipped 60 histories without a failure.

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

## Which readings enter the total?

A packet holds `[2, 1, 33, 66]`. The first number requests two readings.
The meter therefore reports **1 + 33 = 34**. The spare 66 stays unread.
Run this after building the worker to move the alarm threshold by one.

```sh
for floor in 34 35; do
  printf '{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":66,"sized":true,"multiple_of":17,"fail_at":%s},"blob":"AXicY2EAAi5GIMEEoRghlCKEcgIABPcAlw=="}\n' "$floor" |
    build/worker | grep -o '"verdict":"[a-z]*"'
done
```

Expect `fail` at 34 and `pass` at 35. Both runs admit the total because
34 is divisible by 17. Change the divisor to 3 and remove the `grep`
pipeline to see the rejection error.

## Can the same packet trip the alarm?

Set an alarm at 13 and give each reading a limit of 10. Then share
the same limit across the whole packet. Use the same seed both times.

```sh
for shared in false true; do
  printf '{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":%s,"fail_at":13,"shrink":false}}\n' "$shared" |
    build/worker | grep -o '"draws":\[[0-9,]*\]\|"status":"[a-z]*"' | awk '!seen[$0]++'
done
```

The first run fails with `[3,7,3,3]`. The readings sum to exactly 13.
With the shared limit each of three readings can reach at most 3.
This time `[3,2,1,1]` passes. Set `shrink` to `false` explicitly to
keep the first failure unchanged.

## What if an empty packet fails?

Lower the alarm threshold to zero. The same readings still fail, but
so does a packet with no readings. Ask the runner to shrink it.

```sh
printf '%s\n' '{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":0,"shrink":true}}' |
  build/worker | grep -o '"draws":\[[0-9,]*\]' | sed -n '1p;$p'
```

The first draw is `[3,7,3,3]`. The last is `[0]`, the count alone.
Its total is zero.

## Which reading keeps the alarm on?

Raise the threshold to one. This time the empty packet passes.
Look for the first shorter packet that still fails.

```sh
printf '%s\n' '{"seed":38,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"fail_at":1,"shrink":true}}' |
  build/worker | sed 's/^.*"trace":\[//' | grep -o '"draws":\[[0-9,]*\]' | awk '!seen[$0]++' | head -4
```

The runner starts from `[3,1,10,4]`. It tries `[0]`, keeps `[1,1]`,
then tries `[1,0]`. The last attempt passes. The smallest failure is
one reading of one.

Change the seed to `275` and replace `awk` and `head` with
`sed -n '7,12p'` to see the first six shrink attempts. From
`[3,7,3,3]`, the runner keeps `[1,7]`. The packet `[1,0]` passes.
It tries seven twice as a count, but neither attempt supplies any
readings. Both stop with `interrupted`. Lowering the reading to one
gives the same smallest failure, `[1,1]`. A failing packet whose first
reading is zero still falls outside this search.
