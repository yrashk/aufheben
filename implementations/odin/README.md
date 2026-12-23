# Native Odin engine

## Check an unsigned bound

Use an Odin test procedure to draw from an inclusive interval. Naming the draw
makes it easier to locate in a failure.

[Verification](#verification)

```odin
package example

import "core:testing"
import "../hegel"

@(test)
bounded :: proc(t: ^testing.T) {
    hegel.test(t, proc(tc: ^hegel.Test_Case) {
        n := hegel.draw(tc, hegel.integers(u64, 1, 100), "n")
        hegel.expect(tc, n <= 100)
    }, {seed = 42, test_cases = 32})
}
```

### What to expect

The upper endpoint is 100. Changing the expectation to `n < 100` would reject
a legal draw.

---

**Native adaptation.** This frontend retains upstream code and runs on a local engine.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

Import `hegel` from this directory. The stream, property runner, collection generators,
shrinkers and tape codec run in Odin. The only system library calls for
sampling and compression are to libm and zlib. The original
[Odin baseline](../../baselines/reports/odin.json) retains its own Rust
engine. See [F12](https://yrashk.com/aufheben/findings.html#F12)
for the different outcome when filtering rejects every input.

Use `run` or `run_with_data` for a result you can inspect. Set
`Settings.reproduce` to a failure's blob to replay it before calling
`destroy_run_result` on the original. The observer receives a borrowed
node slice valid during the callback. Drawn data lives in a per-case
arena. As in the original, assertion and rejection jumps skip intervening
defers. Keep resources that require cleanup outside the property.

## Verification

Tested with Odin dev-2026-08-nightly 902106f on Linux x86-64 with clang
and zlib. From this directory run

```bash
mkdir -p build
odin test tests -out:build/tests
odin build check -out:build/check
build/check ../../fixtures/*.json ../../fixtures/oracle/*.json
```

All 72 tests passed, including selected upstream tests and native
regressions. The verifier compared 739 runs with 25,261 callbacks and
replayed 198 blobs. It skipped no runs. Without path
arguments the checker speaks the JSON-lines protocol.

With the oracle environment active, use Bash

```bash
cd ../../properties
w=../implementations/odin/build/check
families=(--family bounded-integral --family integer-byte-window --family integer-tag-window --family boolean --family probability-mantissa --family probability-neighbors --family probability-half --family integer --family integer-tails --family integer-landmarks --family unsigned64 --family shifted-divisible --family mapped-window --family exhausted --family sparse)
python recheck.py reports/{odin-scalars-before,haskell-scalars-second,haskell-scalars-before,bounded-integral-before,erlang-scalars,byte-window,elixir-scalars,clojure-scalars,clojure-int32,ocaml-scalars,ocaml-scalars-before,ocaml-shrink,ocaml-shifted-divisible,ocaml-shifted-divisible-second}.json "${families[@]}" --worker "$w"
python -S mixed_campaign.py --offline reports/prefix-integers.json --worker "$w"
python differential.py --family signed-wide-tail "${families[@]}" --cases 96 --vary-budget --seed 3331897428291237741 --out /tmp/odin-scalars.json --worker "$w"
# Deliberate corruption, expect exit 1
python differential.py --control --family integer --cases 16 --seed 372099174 --out /tmp/odin-control.json --worker "$w"
```

The [initial campaign](../../properties/reports/odin-scalars-before.json)
at seed 8137632663215161832 exposed [F86](https://yrashk.com/aufheben/findings.html#F86).
The corrected sampler matched 10,448 historical programs and six reductions.
The [second campaign](../../properties/reports/odin-scalars.json)
matched 1,536 new programs in 16 families. Mixed generation and replay
matched 21 raw and 43 compressed tapes with prefix and malformed controls.
Deliberate forced-flag corruption produced nine differences and reduced
the first to 0…5.

## Collections and sum reduction

Use `lists`, `unique_lists`, `sets`, `maps` and `arrays` with typed
generators. For example, this property shrinks to a pair with sum 12.

```odin
result := hegel.run(proc(tc: ^hegel.Test_Case) {
    xs := hegel.draw(tc, hegel.lists(hegel.integers(int, 0, 9), 2, 2))
    hegel.expect(tc, xs[0]+xs[1] < 12)
}, {seed = 5, test_cases = 256})
defer hegel.destroy_run_result(&result)
```

The worker samples permutations, subsequences and dictionary keys by
position. Typed `maps` can draw arbitrary keys and retry duplicates.
The two paths have different choice histories. Each variable collection
records continuation decisions, including forced starts and stops.
Fixed lengths omit these decisions. The engine groups spans by label,
including empty spans, when copying values across nested generators.

Sum reduction covers fixed pairs and variable-length lists of signed
integers with the same bounds, starting at zero
and ending at most at the signed 64-bit maximum. Intermediate arithmetic
uses i128. The reducer tries deletion, shared offsets, individual
simplification and redistribution. It stops after 500 improvements.
Other fixed lengths can replay a failure blob against a sum predicate
when the running total fits signed i128.

Variable lists record a continuation bit before each element and a final
stop. When a cut leaves the property waiting for another choice, the
observer still sees the interrupted attempt. At seed 1451875 with budget
one, lists of three to four integers from zero to two repeat the same
five-choice prefix three times while shrinking a sum of at least one.
The native tests also check a second redistribution pass at seed
4347296510 and generate thresholds with Odin itself.

At seed 1451900 and budget three, deletion leaves three threes. The
next probe lowers only the middle element. The native regression checks
the next six probes and the total of 198 calls. The worker requires a
threshold for list replay and reports the consumed choices even when
raising that threshold makes the callback pass.

```bash
# From properties/
w=../implementations/odin/build/check
python list_replay.py --worker "$w"
python recheck.py reports/{list-multiple-high-before,list-minima-extra,list-extra-boundary}.json --worker "$w" --replay --check-fixed
```

All seven focused checks passed. The 114 histories matched, including
55 independent replays and 55 changed predicates.

To check the sum programs from the properties directory in Bash, run

```bash
w=../implementations/odin/build/check
python differential.py --family sum --family sum-span --family sum-nonempty --family sum-min-two --family sum-triplets --family sum-pairs --family sum-wide-pairs --family sum-byte-boundaries --family sum-continuation --family sum-required-triples --family sum-required-four --cases 48 --seed 1451871 --vary-budget --out /tmp/odin-sums.json --worker "$w"
python list_minima.py --worker "$w" --out /tmp/odin-minima.json --seed 1451873 --cases 64
python recheck.py reports/{list-minima-before,ruby-list-minima-before,list-minima-multiple,nim-redistribution-before}.json /tmp/odin-sums.json /tmp/odin-minima.json --worker "$w" --replay --check-fixed
```

Rechecking these seeds and reports matched 736 generated programs, four
reductions, 564 blob replays and 564 changed predicates. Larger collections
and arbitrary predicates remain outside this evidence.

From `properties/`, with Bash and the pinned oracle environment, run

```bash
w=../implementations/odin/build/check
python differential.py --family list --family list-boundaries --family list-saturation --family list-precision --family fixed-vector-copies --family flags --family palette --family product --family records --family permutation --family subsequence --family repeated-populations --family dict --family dict-capacity --family flatmap --family filter --family filter-boundaries --family discard --cases 48 --vary-budget --seed 1451791 --out /tmp/od179a.json --worker "$w"
python differential.py --family nested --family nested-limits --family nested-alias-paths --family branch --family alias-branches --family mixed-records --family set --family unique --family unique-pressure --family unique-precision --cases 64 --vary-budget --seed 1451792 --out /tmp/od179b.json --worker "$w"
python differential.py --family fixed-pair-sum --family fixed-pair-bytes --family fixed-pair-wide --cases 128 --vary-budget --seed 1451793 --out /tmp/opair179.json --worker "$w"
python recheck.py reports/zig-pair-limit-before.json reports/{fixed-pair-before,fixed-pair-bytes,fixed-pair-fresh,fixed-pair-wide,fixed-pair,ocaml-pairs-small,ocaml-pairs}.json --worker "$w" --replay --check-fixed
python recheck.py reports/{erlang-sum-before,elixir-list-before,elixir-deletion-before,sum-continuation-before,sum-required-triples-before,sum-pairs-before,sum-triplets-fresh,java-sums-fixed,java-sum-bytes,fixed-pair-wide}.json --replay-only --check-fixed --worker "$w"
python pair_replay.py reports/fixed-pair-wide.json --worker "$w"
python -S mixed_campaign.py --offline reports/prefix-integers.json --worker "$w"
python mixed_campaign.py --integer-tapes --cases 128 --seed 1451794 --worker "$w"
python recheck.py reports/pair-limit.json reports/pair-cache.json --replay --check-fixed --worker "$w"
```

All 1,504 new collection and 384 new pair programs matched.
The [Swift collection campaigns](../swift/README.md#collections-and-filter-retries)
supplied 2,052 additional inputs and six reductions. The historical
pair reports supplied 1,600 programs and four reductions, including
1,008 replays and 1,008 changed predicates. Strict list replay matched
906 failures and 906 changed predicates, skipping 414 nonfailures.
Fourteen wide failures yielded 42 prefix checks and 42 negative controls.
The mixed-tape tests covered 64 saved and 128 fresh programs, including
47 raw and 81 compressed fresh tapes.

## Binary trees

`binary_tree` takes a leaf generator and a function that combines two
children of the same type. To count leaves in a property, give each
leaf weight one and sum the weights at every branch.

```odin
add :: proc(a,b: int) -> int {return a+b}
tree := hegel.binary_tree(hegel.integers(int,1,1),add,5,7)
count := hegel.draw(tc,tree)
hegel.expect(tc,1<=count && count<=7)
```

Depth zero allows only a leaf. A tree may use fewer leaves than its
limit. Replay consumes the choices of discarded attempts and returns
only the final successful value. The worker accepts signed i128 leaves,
depths 0 through 1,024 and positive leaf limits. General tree shrinking
remains open.

From `properties/`, 128 fresh programs across four families matched,
as did 128 replay probes and all 11 forced-marker controls.

```bash
w=../implementations/odin/build/check
python differential.py --family tree --family tree-limits --family tree-budgets --family tree-capacity --cases 32 --vary-budget --seed 1451982 --out /tmp/odin-trees.json --worker "$w"
python tree_replay.py reports/haskell-trees.json --worker "$w"
python tree_markers.py --worker odin "$w" --out /tmp/odin-markers.json
```

## Signed integers beyond i128

Use `big_integers` to draw a `^big.Int` from two inclusive bounds.
The generator copies both endpoints. For example, this interval has
only two choices and straddles the lower signed 128-bit limit.

```odin
lo := hegel.big_number("-170141183460469231731687303715884105729")
hi := hegel.big_number("-170141183460469231731687303715884105728")
x := hegel.draw(tc,hegel.big_integers(lo,hi))
hegel.expect(tc,hegel.big_cmp(lo,x)<=0 && hegel.big_cmp(x,hi)<=0)
```

Use `big_text(x)` for exact decimal output. For wide draws, observer
nodes expose decimal strings in `value.wide`, `bounds.lo` and `bounds.hi`.
The worker accepts endpoints up to 4,096 decimal characters including
the sign. The decoder allows 4,096 bytes per integer. Wide scalar
generation and replay can cross zero. Shrinking outside i128 currently
covers one-sided ranges with a distance of at most 2^128 − 1 between
endpoints. Wide divisibility checks accept positive i64 divisors.

From `properties/`, these checks matched 768 programs, 455 failure
replays and 455 changed predicates. The bigint family includes bounds
near 2¹⁰²⁴. The two replay block families cover 192 failures with varying
byte widths and repeated patterns. Generation checks exact blob strings.
Strict replay checks decoded tape bytes and requires a passing event for
each changed predicate. It skipped the 25 programs without a failure.

```bash
w=../implementations/odin/build/check
python differential.py --family signed-cardinality --family bigint --family integer-i128-seam --seed 1451990 --cases 96 --vary-budget --out /tmp/odin-wide.json --worker "$w"
python differential.py --family i128-failure --family wide-offset-failure --family wide-residue --seed 1451990 --cases 96 --vary-budget --out /tmp/odin-offsets.json --worker "$w"
python differential.py --family replay-block-width --family replay-block-pattern --seed 1451990 --cases 96 --vary-budget --out /tmp/odin-blocks.json --worker "$w"
python recheck.py /tmp/odin-wide.json /tmp/odin-offsets.json /tmp/odin-blocks.json --worker "$w" --replay --check-fixed
python recheck.py /tmp/odin-offsets.json /tmp/odin-blocks.json --worker "$w" --replay-only --check-fixed
```

## Scope

The public API includes typed integers through i128 and u128, booleans, floats,
mapping, filtering, sampling, composite generators, assertions and
reproduction. The worker supports wide scalar integers and assumes
affine arithmetic fits i128. It
supports mixed primitive tuples for generation and explicit replay.
See the [copy mutation checks](../../properties/README.md#mapped-tuple-mutation).
The `counted_integers` helper returns the count followed by its values.
Count-based reduction covers empty minima through upper bound 32 and
positive minima through ten. Fixed and dynamic DEFLATE blocks for 9–4,096 byte
tapes follow [miniz_oxide 0.8.9](LICENSE.miniz). Other lengths use zlib.
The dynamic encoder limits the header codes to seven bits. Try the
[31-item regression](tests/compression_test.odin) with
`odin test tests -define:ODIN_TEST_NAMES=hegel_tests.header_limit`.
It checks that writing the same choices produces the original bytes.
General multi-choice shrinking, other fixed-length sums, float shrinking,
mixed text tapes and arbitrary-width reduction remain open. Single integer shrinking groups failures by source location.
Derandomization uses seed zero. Only generation, optional shrinking,
filter health checks and explicit replay have engine support. Database
storage, profiles, statistics, verbosity, unbounded settings, targeting,
multiple failures and full original API and test parity remain open.
Tape decoding is limited to 16 MiB and 2²⁰ choices.

## Attribution

[hegel-odin 19fa871](https://github.com/deepankarsharma/hegel-odin/tree/19fa871022c614961d6f68794f0a13675f6a5086)
is distributed under [Apache-2.0](LICENSE). The generator, numeric,
runner and test case API files are adapted and marked. Tests retain
the original helper and selected original test bodies. See also
[Hegel](LICENSE.hegel) and [SunPro](LICENSE.expm1).

## Replay two readings from a wide range

`counted_integers` supports generation through 1,024. During replay it checks that the tape contains enough choices before allocating the sequence. Try this after building the checker.

```bash
printf '%s\n' '{"op":"replay","program":{"kind":"counted","lo":0,"hi":2147483647,"sized":true,"fail_at":2},"blob":"AAMAAAAACgEAAAACAAoBAAAAAQAKBAAAAP///z8="}' | build/check
```

Expect `draws` of `[2, 1, 1073741823]` and a `fail` verdict because the
count reaches two. With `sized` enabled, the last reading is exactly at
the limit of `floor(2147483647 / 2)`. Change `hi` to `2147483645` and
replay rejects the same tape because the limit falls by one.

## Dependent integer draws

The worker draws two endpoints, then draws within their inclusive range.
The [sampling campaign](../../properties/README.md#dependent-sampling-cutoff)
matched 472 generated cases and one reduction, including changes to the
interval during mutation. General dependent shrinking remains open.

## Mutation and shrink controls

From `properties/` both deliberate corruptions should return a nonzero
exit code. All 16 nested traces exposed the altered forced flag. Fifteen
pair programs entered shrinking and all 15 exposed the altered acceptance
decision. The other program produced no shrink callback to change.

```bash
w=../implementations/odin/build/check
python differential.py --family nested --cases 16 --control --seed 1451795 --budget 11 --out /tmp/odneg179.json --worker "$w"
python differential.py --family fixed-pair-sum --cases 16 --control --seed 1451796 --budget 64 --out /tmp/opneg179.json --worker "$w"
```

## IP addresses and UUIDs

Use `hegel.draw(tc, hegel.ipv4())` for a network-order `u32` and
`hegel.draw(tc, hegel.ipv6())` for a `u128`. For mixed addresses, call
`hegel.address_version(tc)` and draw the corresponding family. Use
`hegel.ipv4_in(0xc0000200, 24)` to include both endpoints of a canonical
IPv4 subnet. `hegel.uuids(4)` sets version 4 and RFC variant bits in a
`u128`. Versions 1 through 5 are supported. Only unversioned UUIDs can
opt into the nil branch with `hegel.uuids(allow_nil=true)`.

From `properties/`, this campaign matched 256 generated programs. The
[native tests](tests/native_test.odin) also replay a combined IP and UUID
failure with a changed predicate. General address shrinking remains open.

```bash
python differential.py --family ipv4 --family ipv4-boundaries --family ipv6 --family uuid \
  --seed 1452046 --cases 64 --vary-budget --out /tmp/odin-addresses.json \
  --worker ../implementations/odin/build/check
```

### Sized bytes and Unicode

`g, ok := hegel.sized_generator(seed, 32, {kind=.Binary, maximum=64})`
creates a standalone iterator. After checking `ok`, call
`value, more := hegel.next_sized(&g)` until `more` is false. The byte
mode returns raw bytes in an Odin string. Use `.Text` for Unicode,
`.Alphabet` with an explicit alphabet, or `.Characters` with scalar
bounds, a codec limit and both lengths set to one. Lengths count
bytes or Unicode scalars, respectively. Supply a caller-owned arena.
The iterator supports lengths up to 1,024. Call
`value, consumed, valid := hegel.replay_sized(&g, blob)` to replay
one standalone tape without advancing the iterator. Check `valid`
before using the value and consumed blob.

Odin dev-2026-08-nightly 902106f matched 480 varied-budget cases at
seed 1452055. From `properties/` after building the worker, run

```bash
python differential.py --cases 48 --vary-budget --seed 1452055 \
  --family binary --family byte-lengths --family byte-plateau --family text \
  --family alphabet --family alphabet-order --family unicode --family unicode-seams \
  --family character-filters --family string-boundaries --out /tmp/odin205.json \
  --worker ../implementations/odin/build/check
```

All 320 standalone replay cases matched with raw and compressed tapes.
The check also removes the last choice when present and expects rejection.
Run from `properties/` with the same worker.

```bash
python address_replay.py reports/clojure-sized.json \
  --worker odin ../implementations/odin/build/check --out /tmp/odin-sized-replay.json
```

### Floating-point choices

Use `hegel.draw(tc, hegel.floats(f32, -1, 1))` for inclusive bounds or
`hegel.draw(tc, hegel.floats(f64))` for the full binary64 domain.
Binary32 bounds must be exactly representable. The native sampler saves
the original binary64 choice before projection. For example, at seed 9
with a one-call budget the unbounded binary32 draw is positive even
though its choice is negative. Replay of `AAEAAAACNQXqTEdiT84=` therefore
fails when the lower bound becomes zero. The native test checks this
case and changes the failure predicate separately.

From `properties/` with hegeltest 0.6.1 and libhegel 0.53.8, run

```bash
w=../implementations/odin/build/check
fams=()
for k in float32 float64 float-adjacent float-bounds float-extremes float-fraction float-normal-seam float-subnormal float-zero; do
  fams+=(--family "$k")
done
python differential.py "${fams[@]}" --cases 32 --seed 1452094 --vary-budget --out /tmp/odin209.json --worker "$w"
python float_bounds.py --out /tmp/odinb209.json --worker odin "$w"
python address_replay.py reports/rust-floats.json --out /tmp/odinr209.json --worker odin "$w"
```

All 288 fresh histories matched. All 36 boundary choices reproduced and
were rejected after a bound changed. The worker also matched 864
standalone replay probes in both raw and compressed envelopes.

The ten saved campaigns also matched all 3,465 histories, including
reduced examples. Repeat with the same environment and worker.

```bash
python report_matrix.py reports/{rust-floats,rust-adapted-floats,float-rank-before,float-zero-before,float-zero-neighbor,java-floats-before,clojure-floats,ocaml-floats,swift-floats,zig-floats}.json \
  --out /tmp/oding209.json --worker odin "$w"
```

### Unused sized records

Scalar replay checks the full declared length of byte and text records.
It preserves unused words without converting them to characters. A sized
record cannot satisfy a numeric draw. The [scalar tape comparison](../../properties/README.md#scalar-tape-compatibility)
matched 1,296 probes after this change, including the unused byte and text
suffixes that previously caused 64 differences.

## Cloned streams

Use `hegel.branch_plan` with a slice of `Branch_Step` values. The root
is stream 0. Each `.Clone` operation creates the next numbered child
of its `source`. Draw `.Integer` with decimal bounds or `.Boolean` from
any stream already created. Keep the steps and returned values alive
in a scoped arena, as in [the native tests](tests/branches_test.odin).

`branch_check` takes a plan, seed, budget, shrink flag, property and
optional data pointer and replay blob. Its property receives the draws
in callback order and returns true for failure. Use `branch_sum` to
sum them without narrowing the values. `branch_replay` returns the
consumed draws independently of any predicate.

For example, with seed 42, budget 32 and two integers from 0 to 100,
a failure at sum 17 reduces to [0, 17] when both draws share a child.
If the draws visit two siblings in reverse creation order, the result
is [17, 0]. Capping the second draw at 9 in a nested child gives [8, 9].
The native tests replay these tapes with a threshold of 18 and check
that each now passes.

Generation and replay support interleaving and empty children to depth
100. Shrinking supports an integer or pair at the end of a clone chain,
and two direct siblings with one integer each. A pair in one child needs
identical domains or two nonnegative zero-based domains. Each interval
must have width less than 2⁶¹ for shrinking. Shrinking Boolean leaves,
larger child groups and arbitrary interleaving remains open.

From `properties/` with hegeltest 0.6.1 and libhegel 0.53.8, the following
campaign matched 416 fresh programs across 26 families. All 292 failures
replayed with identical blobs and matched again after changing the
predicate. The other 124 programs had no failure to replay. The two saved
reports matched 492 histories. Editing their failure tapes and schedules
exercised 2,505 replay checks, and 42 more probes tested unused prefixes
and suffixes.

```bash
w=../implementations/odin/build/check
families=()
for f in clone-{streams,failures,cancellation,interleaved,idle-chain,shrink,window,offset-window,unsigned-seam,siblings,sibling-window,pair,pair-nested,pair-positive,pair-negative,pair-window,pair-above,pair-below,pair-wide,pair-limits,sibling-bounds,pair-primitive,sibling-offsets,pair-limit-window,sibling-seams,pair-transfer}; do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --vary-budget --cases 16 --seed 1452752 \
  --out /tmp/odin-streams275.json --worker "$w"
python report_matrix.py reports/{clever-streams,clever-pairs}.json --worker odin "$w" --out /tmp/odstream.all.json
python clone_replay.py reports/{clever-streams,clever-pairs}.json --worker "$w"
python clone_prefix.py --worker odin "$w" --out /tmp/odstream.prefix.json
python recheck.py /tmp/odin-streams275.json --replay-only --check-fixed --exact-blob \
  --worker "$w" --record /tmp/odstream.strict.json --ids odin
```

### Compression across child boundaries

A clone's count and its integer bytes share a compression block with
the parent. For the pair [2⁴⁸⁰, 2⁴⁸⁰ + 1], a full search for the longest
match gave a different blob from the reference. The native writer now
follows the reference's bounded search for earlier byte sequences.
The [native tests](tests/compression_test.odin) pin that blob and a
second one containing two copies of 2¹⁰²⁴. They also inflate 2,628
blocks with different lengths and repetition periods.

All 454 saved histories matched. To repeat the comparison and strict
replay from `properties/` use the same pinned environment.

```bash
cases=(reports/{child-limits,branch-blocks-before,branch-blocks,branch-probe,branch-blocks-shrink}.json)
w=../implementations/odin/build/check
python report_matrix.py "${cases[@]}" --worker odin "$w" --out /tmp/odin-block-matrix.json
python recheck.py "${cases[@]}" --replay-only --check-fixed --exact-blob \
  --worker "$w" --ids odin --record /tmp/odin-block-strict.json
```

## Can a negative number come back positive?

Save −10⁶²⁴. Its last signed byte must be `fe`. Changing it to `7e`
leaves the other 259 bytes alone and turns the number positive. A check
that only looks at the original callback misses this error.

Run `odin test tests -out:build/tests -define:ODIN_TEST_NAMES=hegel_tests.negative_decimal`.
The [test](tests/decimal_test.odin) checks the last byte before compression,
then opens the saved recording and compares the entire decimal number.
Try −10¹⁰²⁴ as well. Its last byte must be `fc`.

## How far apart are the two copies?

A single integer contains the letters `ABCDEFGHIJK` twice, with a long
run of zeros in between. The second copy starts 4,050 bytes after the
first. The recording can point back to those eleven letters instead of
storing them twice.

Save as `build/distance.odin` and run `odin run build/distance.odin -file`.

```odin
package main

import "../hegel"
import "core:encoding/base64"
import "core:fmt"

main :: proc() {
    saved :: "AXic7dc5EQAgEATBvZQETfyffyvEIIGUqmkXbbrc9lKIKZfa+phLAAAAAADgFw+jtwNctQcW"
    raw, ok := hegel.decode_envelope(saved)
    assert(ok)
    // Ten bytes describe the list of choices and the integer.
    fmt.println(string(raw[10:21]), string(raw[4060:4071]))
    assert(base64.encode(hegel.short_block(raw)) == saved)
}
```

Expect `ABCDEFGHIJK ABCDEFGHIJK`. Change 4,060 to 4,061 to see the second copy start at B.
The final assertion checks that saving the original choice reproduces the exact recording.

## Which prices belong to the receipt?

A scanner records `[2, 3, 4, 8]`. The first number says to read two
prices. The final 8 is a leftover. Does the bill reach seven?
Run this from the package directory after building the worker.

```sh
build/check <<'EOF'
{"op":"replay","program":{"kind":"counted-sum","lo":0,"hi":8,"sized":true,"fail_at":7},"blob":"AXicY2EAAi5GIMEEoZghFAuE4gAAA/MAQg=="}
EOF
```

Look for `"draws":[2,3,4]`. The worker uses `counted_integers` to
read the packet. Adding 3 and 4 reaches the threshold, so the verdict
is `fail`. Raise `fail_at` to 8 to get a pass with the same saved bytes.

## Can a shared limit silence the alarm?

A meter sends up to ten readings and raises an alarm if they add up
to 13 or more. Run the same seed twice after building the worker.

```sh
build/check <<'END'
{"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":false,"fail_at":13,"shrink":false},"seed":275,"budget":1}
{"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":true,"fail_at":13,"shrink":false},"seed":275,"budget":1}
END
```

The first number in each tape tells you how many readings to expect.

| Limit | First tape | Total | Result |
| --- | --- | ---: | --- |
| Ten per reading | `[3, 7, 3, 3]` | 13 | Fail |
| Ten shared | `[3, 2, 1, 1]` | 4 | Pass |

Sharing gives each reading at most three units. Lower `fail_at` to
four to see both packets trigger the alarm. With shrinking off, the
runner keeps the packet that first triggered it.

## Why try a larger packet after reaching zero?

Suppose a meter must report a positive total. An empty packet already
breaks that rule. The shrinker still checks nearby counts. Watch the
first three probes by sending this line to the worker.

```json
{"seed":0,"budget":2,"program":{"kind":"counted-sum","lo":0,"hi":5,"sized":false,"fail_at":0,"fail_through":0,"shrink":true}}
```

| Draws | What the meter received | Verdict |
| --- | --- | --- |
| `[1, 4]` | One reading of four | Pass |
| `[5, 2, 3, 0, 4, 5]` | Five readings totaling fourteen | Pass |
| `[2]` | A count of two with no readings available | Interrupted |

Add `"multiple_of": 3` inside `program`. The first two totals now
get rejected. The third probe still runs out of readings. The final
tape stays `[0]`, the count followed by no readings.

## Which reading broke the silence?

A disconnected meter should report only zeros. The first packet to
break that rule contains a one and a zero. Can we drop either reading?

Send this request to the worker.

```json
{"seed":42,"budget":16,"program":{"kind":"counted-sum","lo":0,"hi":2,"sized":false,"fail_at":1,"shrink":true}}
```

The runner tries an empty packet. It passes. Keeping just the first
reading still exposes the signal, so the runner accepts `[1, 1]`.
The first one is the count. Replacing the remaining reading with
zero makes the test pass again.

Add `"fail_through": 1` inside `program`. The last probe, `[1, 2]`,
now passes. The smallest failure stays the same under both rules.

## Can seven shrink to one?

Send the request below to the worker. Look for the first failure
and the two attempts marked `"accepted": true`.

```json
{"seed":275,"budget":1,"program":{"kind":"counted-sum","lo":0,"hi":10,"sized":false,"fail_at":1,"shrink":true}}
```

| Readings | Tape | What changed |
| --- | --- | --- |
| 7, 3, 3 | `[3, 7, 3, 3]` | First signal |
| 7 | `[1, 7]` | Dropped the last two readings |
| 1 | `[1, 1]` | Lowered the remaining reading |

Why does `[7]` appear twice in the trace? Removing the count leaves
seven in the count position. Each attempt now asks for seven readings
and has none left. Both are interrupted. A single reading of seven
needs **two** choices, `[1, 7]`.
