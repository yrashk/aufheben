# Maintenance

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

## Wide failure tapes

From `properties/`, run the following controls.

The first two runs matched 58 boundary cases and 1,548 generated tape
variants. The historical run matched 323 failure replays and 323 changed
predicates. It skipped 60 histories without a failure.

```sh
w=../implementations/v/build/worker
python scalar_replay.py --signed-boundary --worker "$w"
python scalar_replay.py --cases 32 --seed 1452466 --worker "$w"
python wide_replay.py --worker v "$w" --out /tmp/v-wide-replay.json
python recheck.py reports/signed-wide.json reports/wide-offset-before.json \
    reports/wide-residue-local.json reports/ocaml-block-before.json \
    --replay --check-fixed --exact-blob --worker "$w"
```
