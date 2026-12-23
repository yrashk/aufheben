# Native Elixir engine

## Replay an even counterexample

Use an assumption to discard odd numbers. Raise when an accepted number
reaches 17.

[Verification](#verification)

```elixir
alias Hegel.{Generators, TestCase}

body = fn tc ->
  x = TestCase.draw!(tc, Generators.integer(min_value: 0, max_value: 255))
  TestCase.assume(tc, rem(x, 2) == 0)
  if x >= 17, do: raise("too large #{x}")
end

try do
  Hegel.test!(body, seed: 7, test_cases: 128, print_blob: false)
rescue
  failure in Hegel.Failure ->
    IO.puts(failure.message)
    # Raises Hegel.Failure again with x = 18.
    Hegel.replay_blob!(body, failure.blob)
end
```

### What to expect

The first failing even number is 18. The rescue clause prints the failure and
replays the same choices, so the second exception is intentional.

---

**From scratch.** This frontend independently implements part of an existing API.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

This implementation targets [Marko Vukovic’s Elixir API](https://github.com/mvkvc/hegel-elixir/tree/82706da487e508097b87bebd283b0daf02149ecb).
It runs entirely on the BEAM. Mix has no package dependencies. OTP supplies
fallback compression and Elixir supplies JSON for the worker. Compare the
[unmodified Rustler baseline](../../baselines/reports/elixir.json) separately.
See the licenses for [hegel-elixir](LICENSE.hegel-elixir),
[Hegel](LICENSE.hegel) and [SunPro’s exponential routine](LICENSE.expm1).

The public replay API confirms the failing example twice, following
[F11](https://yrashk.com/aufheben/findings.html#F11).
A passing replay returns `:ok`. The JSON-lines adapter checks a single
engine replay and returns the completed event and consumed choices.
A local `:observe` callback sees phase, values, verdict, choice nodes
and shrink acceptance. Weighted `boolean(p)` extends the original API.

## Verification

Tested with Elixir 1.19.7 on OTP 28.5.0.9. Use the same MIX_ENV for
compilation and worker execution.

```bash
mix compile --warnings-as-errors
mix test
./worker.sh ../../fixtures
./upstream.sh
```

50 self-hosted tests include nested runs, wide integers, filter limits,
16 independent threshold failures, malformed blobs and closed cases.
The verifier matched 739 complete runs, 25,261 callbacks and 198
standalone failure replays with no skips. The optional upstream
script downloads three checksum-pinned test files to _build and runs 26
selected test bodies unchanged. It covers basic and mapped generators,
exceptions, notes, seeds and replay. The full upstream suite remains open.

From properties/ using Bash and the pinned oracle environment, run

```bash
w=../implementations/elixir/worker.sh
python recheck.py reports/clojure-{scalars,int32}.json reports/ocaml-{scalars,scalars-before,shrink,shifted-divisible,shifted-divisible-second}.json --worker "$w"
python recheck.py reports/elixir-scalars.json --worker "$w"
python -S mixed_campaign.py --offline reports/prefix-integers.json --worker "$w"
python differential.py --family integer-tag-window --family boolean --family probability-mantissa --family probability-neighbors --family probability-half --family integer --family integer-tails --family integer-landmarks --family unsigned64 --family bigint --family shifted-divisible --family mapped-window --family exhausted --family sparse --cases 96 --vary-budget --seed 16346693600248719630 --out /tmp/elixir-scalars.json --worker "$w"
# Deliberate corruption, expect a nonzero exit
python differential.py --family integer --cases 16 --seed 372099174 --control --out /tmp/elixir-control.json --worker "$w"
```

Historical replay matched 5,456 generated cases and one reduction. All
1,344 fresh programs matched. Mixed replay passed 21 raw and 43 compressed
examples plus prefix and malformed controls. The forced-flag control
detected nine affected cases and reduced the first to 0…5.

The checked programs use booleans, weighted booleans, integers and affine
maps. Mixed scalar tuples have [generation and replay coverage](../../properties/README.md#elixir-mixed-tuples). Exact reduction covers
one integer choice, fixed pairs, selected variable lists and the
[cloned integer cases](#cloned-streams) below. Other failures get confirmation and final replay
without general reduction. Composites and flat maps are
available for basic draws. General shrinking of compound values remains open.
Only seed, test_cases, print_blob and filter suppression are implemented
among upstream settings. Other options are ignored. No database, native
pool, targets, state machines, general float shrinking, multiple failure grouping
or complete report formatting yet.

### Dependent integer draws

Two draws select the bounds of a third. After ten successful cases,
the engine samples pairs of integer choices. It checks the selected
intervals before choosing which value to copy. If copying an endpoint
collapses the final interval, the last draw must respect its new bounds.
Explicit replay rejects incompatible values. See the
[compact-interval checks](../../properties/README.md#compact-dependent-intervals)
and [F141](https://yrashk.com/aufheben/findings.html#F141).
This coverage concerns generation. General shrinking of dependent
failures remains open.

## Can different recordings contain the same choice?

These two recordings each hold one large integer. The older writer used
zlib for this 1,025-byte body. The current writer follows Rust’s choice of
compression codes. Start `iex -S mix` in either Elixir project.

```elixir
old = "AXicY2QAAq7vzECSEQ5HwSgYBcMZwPM6IwAnCgER"
current = "AXic7dOxDQAACAJBiZ3772orFUOYPxI2eJXNtl8ZgM/Sug4nCgER"
choices = Hegel.Tape.decode(old)
{choices === Hegel.Tape.decode(current), Hegel.Tape.encode(choices) === current}
```

Expect `{true, true}`. The first check compares the choices. The second
checks the exact recording you get when you save the old choices again.
Change the last comparison to use the older recording and only the
second answer turns false.

## Bounded sequence coverage

The [bounded list checks](../../properties/README.md#bounded-lists-and-replay-on-the-beam) cover integer elements, booleans
and samples. Fixed sizes consume no length choice. Variable sizes record
continuation choices, including forced decisions at both limits.
The worker can independently replay a list sum failure and report a
passing callback when the threshold increases.

During explicit replay, a forced continuation consumes one available
slot of any type and records the decision required by the length bounds.
For [F220](https://yrashk.com/aufheben/findings.html#F220), a list of one
or two elements replays `[false, 1, false]` as `[1]` with canonical choices
`[true, 1, false]`. A forced stop at the maximum can be absent. An optional
decision still requires a Boolean slot, and a truncated shrink candidate
still interrupts the callback. Native tests check seven slot types or values
against each of three tape shapes, including an omitted maximum stop.

## Fixed integer pairs

For a list of exactly two integers in the same range from zero to an
inclusive upper bound, the reducer tries both individual and coordinated
changes. The [fixed pair campaign](../../properties/README.md#fixed-pair-reduction-on-the-beam)
compares every probe, including truncated candidates and moves that
preserve the failure but are ineligible for acceptance. Tests cover
sum thresholds. Other predicates and arbitrary multi-choice failures
still need separate checks.

## Variable-length integer lists

For a single list with integer bounds 0 to H, the reducer can remove
entries, lower repeated values together and redistribute a sum between
elements. The [variable-length campaign](../../properties/README.md#variable-list-reduction-on-the-beam)
covers list minima of zero, one and two, including thresholds that need
four nonzero elements. It compares interrupted callbacks as well as
accepted candidates, final choices, failure blobs and independent replays.
The [larger minimum checks](../../properties/README.md#required-list-elements-and-repeated-choices)
exercise three to five required elements when one nonzero value suffices.
Repeated windows distinguish continuation slots from integers even when
both encode as 1. Larger minima, nested reductions and other predicates
need additional checks.

## Nested choices

Both frontends can draw distinct elements in discovery order. For example,

```elixir
alias Hegel.{Collections, Generators, TestCase}
g = Collections.unique(Generators.sampled_from([:a, :b, :c]), 1, 3)
Hegel.test!(fn tc ->
  xs = TestCase.draw!(tc, g)
  true = xs == Enum.uniq(xs)
end, seed: 7)
```

Use `Collections.select(xs, low, high, ordered: true)` to retain source
order when sampling positions. Repeated values can survive when they
occupy different positions. See the [cross-language checks](../../properties/README.md#nested-choices-and-branch-selectors).

### Shrink order after a deletion

At seed 1451900 and budget 3, draw three to five integers between 0
and 3 and fail if their sum reaches 9. The [native regression](test/native_test.exs)
checks 198 callbacks. After accepting a deletion on callback 131,
the engine tries `[3, 0, 3]`. It reaches `[1, 1, 1]` five probes later.
The [saved programs](../../properties/README.md#checking-list-callbacks-across-workers)
also cover fixed pairs and cases where optional elements are necessary.

## Binary trees

`Generators.tree/2` returns a leaf or a pair of trees. The root has
depth zero. The default limits are 32 levels of pairs and 100 leaves.
A leaf budget counts terminal draws across both sides of each pair.

```elixir
alias Hegel.{Generators, TestCase}
leaf = Generators.integer(min_value: -2, max_value: 2)
tree = Generators.tree(leaf, max_depth: 3, max_leaves: 5)
Hegel.test!(fn tc ->
  {{{2, -2}, 1}, {0, -2}} = TestCase.draw!(tc, tree)
end, seed: 0, test_cases: 1)
```

Both Elixir frontends matched 604 historical tree programs and 128
fresh programs with varied budgets. Run these comparisons in
`properties/` with the pinned oracle and both workers built.

```bash
w=../implementations/elixir/worker.sh
a=../implementations/elixir/adapted/worker.sh
python recheck.py reports/{java-tree-capacity,java-trees,trees,tree-budgets}.json --worker "$w" --worker "$a"
python differential.py --family tree --family tree-budgets --family tree-limits --family tree-capacity --cases 32 --vary-budget --seed 1451945 --out /tmp/elfresh194.json --worker "$w"
python recheck.py /tmp/elfresh194.json --worker "$a"
# Deliberately corrupt the forced flag on a discarded branch. Expect a nonzero exit.
python differential.py --family tree --cases 8 --vary-budget --seed 1451946 --control --out /tmp/elcontrol194.json --worker "$w"
```

The negative control exposed three differences and shrank to a tree
of depth one with a single leaf and bounds 0 through 0. Both traces
drew zero, but the fourth callback had a different forced flag.
The native tests reject a missing ordinary stop decision. At the depth
limit and after two completed retries, the engine instead records a
forced false decision even when the tape slot is stale or absent.
General tree shrinking remains open.

## Keep the first failing total

Can three prices add up to 13 if each price is at most ten? Run
one case with shrinking disabled, then share the ten across the basket.

```elixir
basket = fn shared ->
  body = fn tc ->
    prices = Hegel.TestCase.draw_counted!(tc, 10, sized: shared)
    if Enum.sum(prices) >= 13, do: raise("over budget")
  end

  try do
    Hegel.test!(body, seed: 275, test_cases: 1, shrink: false, print_blob: false)
  rescue
    failure in Hegel.Failure -> Hegel.Tape.decode(failure.blob)
  end
end
{basket.(false), basket.(true)}
```

You get `{[3, 7, 3, 3], :ok}`. The leading 3 counts the prices.
Only 7, 3 and 3 contribute to the total. Sharing the ten caps each
price at three, so the second run passes.

## Keep one price

A basket of free samples should cost zero. Seed 38 gives three prices,
1, 10 and 4. Keeping just the first item still breaks the rule.

```elixir
body = fn tc ->
  if Enum.sum(Hegel.TestCase.draw_counted!(tc, 10)) > 0, do: raise("expected free items")
end

try do
  Hegel.test!(body, seed: 38, test_cases: 1, shrink: true, print_blob: false)
rescue
  failure in Hegel.Failure -> Hegel.Tape.decode(failure.blob)
end
```

The result is `[1,1]`. One item costs one. Removing it
or changing its price to zero makes the check pass.

## Lower the first price

Run the [free sample check](#keep-one-price) again, changing seed
`38` to `275`. The prices are now 7, 3 and 3. The first reduction
leaves a single item priced at seven, recorded as `[1, 7]`.
Changing the price to zero would make the basket free. The smallest
price that still breaks the rule is one.

## Shrink to an empty basket

Suppose a refund should have a negative total. Seed 275 gives three
prices, 7, 3 and 3. Even the empty basket breaks this rule because
its total is zero.

```elixir
body = fn tc ->
  prices = Hegel.TestCase.draw_counted!(tc, 10)
  if Enum.sum(prices) >= 0, do: raise("expected a refund")
end

try do
  Hegel.test!(body, seed: 275, test_cases: 1, shrink: true, print_blob: false)
rescue
  failure in Hegel.Failure -> Hegel.Tape.decode(failure.blob)
end
```

The result is `[0]`, a zero count with no prices.

## Sum the two prices

Try this receipt in `iex -S mix` in either frontend.

```elixir
saved = Hegel.Tape.encode([2, 3, 4, 8])
body = fn tc ->
  total = Enum.sum(Hegel.TestCase.draw_counted!(tc, 8, sized: true))
  if total >= 7, do: raise("over budget")
end

try do
  Hegel.replay_blob!(body, saved, print_blob: false)
rescue
  failure in Hegel.Failure -> Hegel.Tape.decode(failure.blob)
end
```

The result is `[2, 3, 4]`. The count of two selects the prices 3 and 4,
which add up to seven. The spare 8 disappears from the new recording.
Raise the limit to eight and the callback succeeds.

## Counted integer draws

`Hegel.TestCase.draw_counted!/3` draws a count from zero to the supplied
maximum and then draws that many integers, returning the elements as a
list. The observer sees the count and each element as separate draws.
With `sized: true`, an element's upper bound is the maximum divided by
the count, rounded down. Otherwise the element upper bound stays equal
to the original maximum.

```elixir
alias Hegel.TestCase

body = fn tc ->
  xs = TestCase.draw_counted!(tc, 10, sized: true)
  TestCase.assume(tc, rem(length(xs), 3) == 0)
  if length(xs) > 0, do: raise("nonempty multiple of three")
end

try do
  Hegel.test!(body, seed: 7, test_cases: 256, print_blob: false)
rescue
  failure in Hegel.Failure ->
    [3, 0, 0, 0] = Hegel.Tape.decode(failure.blob)
    Hegel.replay_blob!(body, failure.blob)
end
```

The reducer targets standalone sequences with failures determined by the
count. It searches positive minima for maxima through ten. Larger maxima
are covered for generation and failures at zero. The [native tests](test/native_test.exs)
check minima through ten, independent replay, changed predicates,
narrowing element bounds and a continuation interrupted after sixteen
new choices. Exact shrinking for element-dependent predicates and
combinations with other draws remains open.

**How big is a recording of 1,024 readings?** The answer depends on
the values. In the [long recording test](test/native_test.exs), 1,012 readings need
two bytes and 12 need one. Add the count and the format’s headers and
the recording reaches exactly 8,192 bytes before compression. This is
the largest body the native writer compresses with the reference
algorithm. Larger bodies can produce different bytes.

From `properties/` with the pinned oracle environment active, run these
checks in Bash after compiling both projects.

```bash
w=../implementations/elixir/worker.sh
a=../implementations/elixir/adapted/worker.sh
families=()
for family in $(python -c 'import differential as d; print(*[x for x in d.FAMILIES if x.startswith(("counted-", "sized-draws"))])'); do
  families+=(--family "$family")
done
python differential.py "${families[@]}" --cases 16 --vary-budget --seed 1452011 --out /tmp/el200all.json --worker "$w"
python differential.py "${families[@]}" --cases 16 --vary-budget --seed 1452012 --out /tmp/el200adapted.json --worker "$a"
python recheck.py /tmp/el200all.json --replay-only --check-fixed --worker "$w" --worker "$a"
python counted_replay.py reports/counted-replay-shrunk.json --all-histories --worker "$w" --worker "$a"
```

Each frontend matched all 288 fresh programs from its own seed across
the 18 counted families. Both passed the 64 saved generation and shrink
histories, 64 changed thresholds and 719 other replay checks apiece.

On the first seed each frontend replayed 174 failures and verified 174
changed predicates. Rechecking the five earlier campaigns below matched
1,216 programs per frontend, including 882 independent failing replays
and 882 changed predicates. From `properties/` run

```bash
python recheck.py reports/{counted-three-wide,counted-zero-fresh,counted-one,counted-two-fresh,counted-upper}.json \
  --replay --check-fixed --worker ../implementations/elixir/worker.sh \
  --worker ../implementations/elixir/adapted/worker.sh
```

## IP addresses and UUIDs

Draw tuples suitable for OTP's inet functions with `Generators.ipv4()`,
`Generators.ipv6()` or mixed `Generators.ip()`.
`Generators.ipv4({192, 0, 2, 254}, 31)` includes both endpoints and
requires a canonical network. `Generators.uuid(version: 4)` returns 16
bytes with the requested version and variant bits. Versions 1 through
5 are supported. `Generators.uuid()` excludes zero and leaves other bits
unrestricted. `Generators.uuid(allow_nil: true)` adds a separate nil flag.

The [native tests](test/native_test.exs) check the eleventh IPv4 draw
from [F178](https://yrashk.com/aufheben/findings.html#F178), subnet
membership and UUID bits. A combined replay checks a 121-bit IPv6 offset,
a nil UUID and a zero input mapped to UUID one. The changed property
passes on the same tape. General address shrinking remains unverified.
See the [Erlang guide](../erlang/README.md#ip-addresses-and-uuids)
for the combined generation comparison.

### Byte strings and Unicode scalars

`Hegel.Generators.binary(min_size: 255, max_size: 257)` counts bytes.
`Hegel.Generators.text(alphabet: "a🙂a", min_size: 2, max_size: 4)`
counts Unicode scalar values. The alphabet is deduplicated. Without it,
text uses all Unicode scalar values. `Hegel.Generators.characters/1`
draws one scalar with optional `:codec`, `:min_codepoint`, `:max_codepoint`,
`:include_characters` and `:exclude_characters` filters. Both frontends
share this engine. [Reproduction commands](../erlang/README.md#byte-strings-and-unicode-scalars)
cover generation and standalone failure replay for both workers.
Each matched all 320 replay probes, including compressed and raw
tapes. General byte and string shrinking remains open.

### Floating choices

`Hegel.Generators.float()` generates finite binary64 values. Options
`:min_value`, `:max_value`, `:exclude_min` and `:exclude_max` control
the endpoints. For example, `float(min_value: 0.0, exclude_min: true)`
excludes both signs of zero. The native extension
`float(width: 32, ieee: true)` uses the portable binary32 distribution
and permits non-finite results. BEAM cannot represent these as floats,
so they are returned as `{:ieee, bits}`. The tape keeps the original
binary64 choice before rounding or overflow remapping.

Both frontends share the sampler. Run `mix test` in each project for
the typed API and changed-bound controls. In the main project run
`./worker.sh ../../fixtures` and `./adapted/worker.sh ../../../fixtures`.
The independent differential campaign used seed 1452092 and 32 fresh
varied-budget cases per float family. All 288 matched. General float
shrinking remains open.

On OTP 28.5.0.9 and Elixir 1.19.7 each worker matched 739 frozen runs,
25,261 callbacks and 198 failure replays with zero skips. Each also
passed 864 standalone replay probes and 36 paired boundary checks.

### Unused text on replay

V1 text declares a count of 32-bit words. Replay accepts a complete
unused text field containing a surrogate or a value above U+10FFFF.
A text draw cannot consume that field. Truncated words invalidate the
tape even when unused. The worker passed 812 scalar replay checks with
`python scalar_replay.py --cases 16 --seed 1452225` and its `--worker`
path from `properties/`.

## Cloned streams

`TestCase.clone/1` opens a child inside a property. The parent, siblings
and descendants can all draw in any order. They expire together when
the callback returns. Each child consumes four words from its parent
when created and inherits the parent's distribution weights.

```elixir
alias Hegel.{Generators, TestCase}
int = Generators.integer(min_value: 0, max_value: 10)

Hegel.test!(fn root ->
  leaf = root |> TestCase.clone() |> TestCase.clone()
  if TestCase.draw!(leaf, int) >= 1, do: raise("found")
end, seed: 100, test_cases: 10)
```

This intentionally fails. The minimum is 1 after 111 callbacks, including
96 interrupted attempts. Replaying `AXicY2RgYGBlhBEMXCCSEQABGAAa` with
the threshold raised to 2 returns `:ok`. To generate and confirm a
failure without shrinking, pass `shrink: false`.

Both frontends support portable stream programs with integer and Boolean
draws, including empty and nested children. Shrinking covers chains with
one or two integers at the leaf and two single-integer siblings.
Both [native test suites](test/native_test.exs) check entropy isolation,
the lifetime of child handles, incompatible inputs and early failure
after a prefix of a longer child tape.

After compiling both workers, run these checks from `properties/`.

```bash
w=../implementations/elixir
families=()
for name in clone-streams clone-failures clone-interleaved clone-idle-chain clone-cancellation clone-shrink clone-window clone-offset-window clone-unsigned-seam; do
  families+=(--family "$name")
done
python differential.py "${families[@]}" --cases 32 --vary-budget --seed 1452094 \
  --out /tmp/elclone2094.json --worker "$w/worker.sh"
python recheck.py /tmp/elclone2094.json --replay --check-fixed --exact-blob \
  --worker "$w/worker.sh" --worker "$w/adapted/worker.sh"
python clone_replay.py /tmp/elclone2094.json \
  --worker "$w/worker.sh" --worker "$w/adapted/worker.sh"
python report_matrix.py /tmp/elclone2094.json reports/{clone-before,go-clone-offset-before}.json \
  --worker elixir "$w/worker.sh" --worker elixir-adapted "$w/adapted/worker.sh" \
  --out /tmp/elclmatrix.json
for worker in "$w/worker.sh" "$w/adapted/worker.sh"; do
  "$worker" "$PWD/fixtures"
done
```

On Elixir 1.19.7 and OTP 28, each path matched 288 fresh histories and
388 historical cases. Each replayed 191 failures with exact blobs and
passed 191 changed predicates. Another 1,400 edits per worker exercised
missing choices, wrong types, bounds and draw order. The separate
`properties/fixtures` verifier now matches all 24 clone runs, 1,293
callbacks and 22 failure replays, including the 13 pair and sibling
runs previously skipped.

### Integer pairs and siblings

For a pair inside one child, both draws must have the same bounds or
both lower bounds must be zero. For example, after three nested clones,
draw an integer in 0…512 and another in 0…10. If the property fails on
sums of at least 19, seed 17 with 64 examples shrinks to `[9, 10]`.
Raising the threshold to 20 passes on the saved tape.

For siblings, create both children before drawing an integer from each.
Their intervals may differ. At seed 1 with a budget of one and bounds
0…100, a failure on sums of at least four shrinks to `[0, 4]` in
creation order. Reading the right child first gives `[4, 0]` in the
callback and preserves the same blob. Both schedules take 111 callbacks,
including 80 interrupted attempts. See the [native tests](test/native_test.exs)
for these cases and positive and negative offsets around 2²⁵⁶.

The following checks run from `properties/` in the pinned environment.

```bash
w=../implementations/elixir
families=()
for name in clone-siblings clone-sibling-window clone-sibling-bounds clone-sibling-offsets clone-sibling-seams clone-pair clone-pair-nested clone-pair-positive clone-pair-negative clone-pair-window clone-pair-above clone-pair-below clone-pair-wide clone-pair-primitive clone-pair-limits clone-pair-limit-window clone-pair-transfer; do
  families+=(--family "$name")
done
python differential.py "${families[@]}" --cases 24 --vary-budget --seed 1452572 \
  --out /tmp/el257.json --worker "$w/worker.sh"
python recheck.py /tmp/el257.json reports/{clone-limits-before,clone-pair-before,clone-sibling-bounds-before}.json \
  --worker "$w/worker.sh" --worker "$w/adapted/worker.sh" --replay --check-fixed --exact-blob
python clone_replay.py /tmp/el257.json --worker "$w/worker.sh" --worker "$w/adapted/worker.sh"
```

Each path matched all 408 fresh programs from the 17 families and
837 historical cases, including five reduced witnesses. Each also
matched 914 exact failure replays, 914 passing callbacks after predicate
changes and 2,016 edits to the fresh replay schedules. The edits include
rescheduling sibling draws, changing bounds and exhausting a child.
These checks cover integer sum predicates. Shrinking longer leaves,
mixed-type branches and arbitrary interleavings remains open.
