# Native Erlang property testing

## Reproduce a failing message

Discard odd integers. For even integers from 17 upwards, raise an error
carrying the value.

[Verification](#verification)

```erlang
Property = fun(TC) ->
    X = hegel:draw(TC, "x", hegel_gen:integer(0,255)),
    hegel:assume(X rem 2 == 0),
    X >= 17 andalso error({found,X})
end,
#{failures := [#{reason := {found,18},blob := Blob}]} =
    hegel:run(Property, #{test_cases => 128, seed => 17, print_blob => false}),
hegel:reproduce(Property, Blob).  % raises {found,18}
```

### What to expect

The first run saves a failure blob. The final call deliberately raises
`{found,18}` again.

---

**Native adaptation.** This frontend retains upstream code and runs on a local engine.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

This is an OTP implementation of the [ghuntley/hegel-erlang API](https://github.com/ghuntley/hegel-erlang/tree/44b4c8e109313f14733b06f2025e64f3c65a0bc9).
The header and test/hegel_tests.erl are unchanged. The public facade and
generator combinators adapt the original [MIT sources](LICENSE.hegel-erlang).
The stream, search, and tape code follow the algorithms used by Aufheben's
Elixir port. See [Hegel](LICENSE.hegel) and [SunPro](LICENSE.expm1) for
attribution. The engine needs only OTP. The separate [original binding
report](../../baselines/reports/erlang.json) uses the upstream NIF.

The API includes check, run, reproduce, named and silent draws, notes,
assumptions, rejection, cleanup and the header macros. Property callbacks
receive a process-local case reference. Nested runs restore the outer case.
Reproduction executes once and rethrows the property exception. Passing
or incompatible choices raise a stale reproduction error. The local
observe option records callback events. Use suppress_filter to exercise
exhaustion. Explicit seeds take precedence over HEGEL_SEED.

## Verification

Tested with OTP 28.5.0.9. Run `./test.sh` here to compile with warnings
as errors, run EUnit and check the corpus without Python or Rust.
The seed test starts three fresh VMs. On a busy machine,
`EUNIT='{scale_timeouts,12}' ./test.sh` gives those VMs time to start.
All six upstream hegel_tests and 51 local tests passed. The local suite
includes self-hosted threshold searches, nested checks, signed byte
boundaries through 128 bytes, incompatible tapes, health checks and cleanup.
The verifier matched 739 runs with 25,261 callbacks and 198 independent
replays with zero skips.

From properties/ with Bash and the pinned oracle environment

```bash
w=../implementations/erlang/worker.sh
python recheck.py reports/{byte-window,elixir-scalars,clojure-scalars,clojure-int32,ocaml-scalars,ocaml-scalars-before,ocaml-shrink,ocaml-shifted-divisible,ocaml-shifted-divisible-second}.json --worker "$w"
python recheck.py reports/erlang-scalars.json --worker "$w"
python -S mixed_campaign.py --offline reports/prefix-integers.json --worker "$w"
python differential.py --family integer-byte-window --family integer-tag-window --family boolean --family probability-mantissa --family probability-neighbors --family probability-half --family integer --family integer-tails --family integer-landmarks --family unsigned64 --family bigint --family shifted-divisible --family mapped-window --family exhausted --family sparse --cases 96 --vary-budget --seed 13013512911302019937 --out /tmp/erlang-scalars.json --worker ../implementations/erlang/worker.sh
# Deliberate corruption, expect nonzero exit
python differential.py --control --family integer --cases 16 --seed 372099174 --out /tmp/erlneg.json --worker "$w"
```

All 6,992 historical programs and one reduction matched. The independent
15-family campaign matched 1,440 fresh programs. Mixed replay checked 21
raw and 43 compressed tapes with prefix and malformed controls. The
forced-flag control detected nine mismatches and reduced the first to 0…5.

## Scope

The portable run adapter covers boolean, weighted boolean, integer and
affine generators, constants, samples, nested tuples, branches, filters,
dependent Boolean lists and distinct or positional collections. Exact shrinking
covers a single integer, fixed pairs, selected variable lists and counted draws. Other failures receive confirmation and
final replay. General reduction for mapped, filtered and dependent generators remains open.
This engine follows the pinned oracle search, including the behavior in
[F80](https://yrashk.com/aufheben/findings.html#F80).
General float shrinking, event, target, database, multiple failures,
Antithesis reporting and full settings and printer compatibility remain
open. Location is accepted for macro compatibility and has no effect.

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

### Mixed scalar tuples

The [mixed tuple campaign](../../properties/README.md#erlang-mixed-tuples)
checks mutation across constants, booleans, integers, samples and mapped
integers. The local `hegel_gen:sampled_from/1` extension draws a zero-based
index, then returns the corresponding element. The original `sample/2`
continues to run a generator repeatedly. The worker encodes native tuples
as JSON arrays. Mutation of groups containing multiple choices remains open.

## Can different recordings contain the same choice?

These two recordings each hold one large integer. The older writer used
zlib for this 1,025-byte body. The current writer follows Rust’s choice of
compression codes. After running `./test.sh`, start `erl -pa ebin`.

```erlang
Old = <<"AXicY2QAAq7vzECSEQ5HwSgYBcMZwPM6IwAnCgER">>,
Current = <<"AXic7dOxDQAACAJBiZ3772orFUOYPxI2eJXNtl8ZgM/Sug4nCgER">>,
Choices = hegel_tape:decode(Old),
{Choices =:= hegel_tape:decode(Current), hegel_tape:encode(Choices) =:= Current}.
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

For the [F163 regression](https://yrashk.com/aufheben/findings.html#F163)
the native test checks 198 callbacks, including the six probes following
a deletion. From `properties/`, run

```bash
w=../implementations/erlang/worker.sh
python recheck.py reports/{list-multiple-high-before,list-minima-extra,list-extra-boundary}.json --replay --check-fixed --worker "$w"
python list_replay.py --worker "$w"
```

The worker matched 112 generated programs, one reduction and one boundary
witness with 55 replays and 55 changed predicates. All seven replay checks
passed, including rejection of a request with no sum threshold.

## Nested and distinct collections

`hegel_gen:one_of/1` draws a zero-based branch index. Tuples, branches
and lists group equivalent generator structures for copying. The copied
prefix may be shorter than the new draw. Generation can then continue
using its own child stream. An explicit failure replay still requires
every choice on the consumed prefix to be present and valid.

```erlang
G = hegel_gen:unique(hegel_gen:integer(0, 3), 2, 5),
hegel:check(fun(TC) ->
    Xs = hegel:draw(TC, G),
    Xs = lists:uniq(Xs)
end, #{seed => 7, test_cases => 32}).
```

Unique draws compare exact Erlang terms, retain first occurrence order
and record every rejected duplicate. The portable adapter sorts integers
only when presenting a set. `filter/2` interrupts the current draw on
three misses. A failed assumption in a property still rejects the case.

`permutation/1` and `subsequence/3` sample positions without replacement.
Equal values may occur at multiple positions. `dict(Keys, Generator, Min, Max)`
requires distinct keys and draws a value immediately after each key.

Run in Bash from `properties/` after `./test.sh` has built the worker.

```bash
w=../implementations/erlang/worker.sh
python differential.py --family records --family nested --family nested-limits --family nested-alias-paths --family branch --family alias-branches --family mixed-records --family unique --family unique-precision --family unique-pressure --family set --family filter --family filter-boundaries --family discard --family flatmap --family permutation --family subsequence --family repeated-populations --family dict --family dict-capacity --cases 24 --vary-budget --seed 7341841 --out /tmp/erl184.json --worker "$w"
# Deliberate corruption. Expect a nonzero exit.
python differential.py --family nested --family filter --family unique-precision --control --cases 12 --budget 12 --seed 7341842 --out /tmp/erl184ctrl.json --worker "$w"
python recheck.py /tmp/erl184ctrl.json reports/{lean-spans-before,swift-nested-before,zig-filter-before}.json --worker "$w"
```

All 480 fresh programs matched. The comparator detected 36 changes
to mutation flags, rejected filter attempts and duplicate retries.
With corruption disabled, all 1,188 generated cases and 13 reductions
matched, including the F155, F156 and F158 regressions.

## Binary trees

`hegel_gen:binary_tree(Leaf, Depth, Leaves)` returns a generator whose
internal nodes are `{Left, Right}` pairs. Leaves come from `Leaf`. Depth
ranges from 0 through 64, and the leaf budget is a positive unsigned
64-bit integer. At depth zero even the root must be a leaf.

```erlang
G = hegel_gen:binary_tree(hegel_gen:integer(-2,2),3,5),
Fail = fun(TC) -> error({found,hegel:draw(TC,G)}) end,
#{failures := [#{reason := {found,{{-2,{-2,2}},0}},blob := Tape}]} =
    hegel:run(Fail,#{seed => 7,test_cases => 1,print_blob => false}),
hegel:reproduce(Fail,Tape).  % raises {found,{{-2,{-2,2}},0}}
```

The [native tests](test/scalar_tests.erl) check 128 generated budgets,
mutation after a retry, exact failure replay and rejection of incompatible
ordinary choices. Branches at the depth limit and retry markers after
two completed retries always record false, even for a missing or stale
slot. Tree failures retain the normalized choices. Tree-specific shrinking
and general recursive combinators remain open.

Run from `properties/` using the pinned oracle after building the worker.

```bash
w=../implementations/erlang/worker.sh
python recheck.py reports/{trees,tree-budgets,java-tree-capacity,java-trees}.json --worker "$w"
python differential.py --family tree --family tree-limits --family tree-budgets --family tree-capacity --vary-budget --seed 14519431 --cases 48 --out /tmp/erl194fresh.json --worker "$w"
# Deliberate corruption. Expect a nonzero exit.
python differential.py --control --family tree-budgets --cases 12 --budget 12 --seed 14519432 --out /tmp/erl194neg.json --worker "$w"
python recheck.py /tmp/erl194neg.json --worker "$w"
```

All 604 saved and 192 fresh programs matched. The negative control changed
a forced flag only inside an abandoned attempt. Ten of twelve programs
exposed this difference. The reduction kept the final draw of 0 on both
sides while changing the first choice of the fourth callback. With the
control disabled, all twelve programs and the reduction matched.

## Keep the first failing total

Can three prices add up to 13 if each price is at most ten? Run
one case with shrinking disabled, then share the ten across the basket.

```erlang
Basket = fun(Shared) ->
    Prop = fun(TC) ->
        Total = lists:sum(hegel:draw_counted(TC,10,Shared)),
        Total >= 13 andalso error({over_budget,Total})
    end,
    hegel:run(Prop,#{seed => 275,test_cases => 1,shrink => false,print_blob => false})
end,
#{failures := [#{blob := BasketBlob}]} = Basket(false),
{hegel_tape:decode(BasketBlob),maps:get(status,Basket(true))}.
```

You get `{[3,7,3,3],passed}`. The leading 3 counts the prices.
Only 7, 3 and 3 contribute to the total. Sharing the ten caps each
price at three, so the second run passes.

## Keep one price

A basket of free samples should cost zero. Seed 38 gives three prices,
1, 10 and 4. Keeping just the first item still breaks the rule.

```erlang
Free = fun(TC) ->
    lists:sum(hegel:draw_counted(TC,10,false)) > 0 andalso error(expected_free)
end,
#{failures := [#{blob := FreeBlob}]} =
    hegel:run(Free,#{seed => 38,test_cases => 1,shrink => true,print_blob => false}),
hegel_tape:decode(FreeBlob).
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

```erlang
Refund = fun(TC) ->
    Prices = hegel:draw_counted(TC,10,false),
    lists:sum(Prices) >= 0 andalso error(expected_refund)
end,
#{failures := [#{blob := RefundBlob}]} =
    hegel:run(Refund,#{seed => 275,test_cases => 1,shrink => true,print_blob => false}),
hegel_tape:decode(RefundBlob).
```

The result is `[0]`, a zero count with no prices.

## Sum the two prices

After compiling, start `erl -pa ebin` and try the same receipt at two limits.

```erlang
Saved = hegel_tape:encode([2,3,4,8]),
Check = fun(Limit) ->
    fun(TC) ->
        Total = lists:sum(hegel:draw_counted(TC,8,true)),
        Total >= Limit andalso error({over_budget,Total})
    end
end,
hegel:reproduce(Check(7),Saved).
```

You get `{over_budget,7}`. The count of two selects the prices 3 and 4,
leaving 8 unread. Try `hegel:reproduce(Check(8),Saved).` to see
`hegel_stale_reproduction`. The callback now passes.

## Count-prefixed integer draws

`hegel:draw_counted(TC, High, Sized)` draws a count N from 0 through High
and returns N integers. With `Sized = true`, each integer is between
0 and `High div max(1,N)`. With `false`, the upper bound stays at High.
The trace exposes the count and each element separately.

```erlang
Property = fun(TC) ->
    Xs = hegel:draw_counted(TC,10,true),
    hegel:assume(length(Xs) rem 3 == 0),
    length(Xs) >= 3 andalso error({found,Xs})
end,
#{failures := [#{reason := {found,[0,0,0]},blob := Blob}]} =
    hegel:run(Property,#{test_cases => 32,seed => 7,print_blob => false}),
hegel:reproduce(Property,Blob). % raises {found,[0,0,0]}
```

The reducer covers a single count-prefixed sequence starting at zero.
A positive minimum requires High at most ten. An empty minimum also
supports larger counts and continuations. General element predicates
and reductions combining multiple counted sequences remain open.

**How big is a recording of 1,024 readings?** The answer depends on
the values. In the [long recording test](test/scalar_tests.erl), 1,012 readings need
two bytes and 12 need one. Add the count and the format’s headers and
the recording reaches exactly 8,192 bytes before compression. This is
the largest body the native writer compresses with the reference
algorithm. Larger bodies can produce different bytes.

One regression came from shrinking eleven elements at seed
7624080738303461111 with High 15, a one-case budget and an ordinary
unsized draw. The initial tape contained three copies of 13 and two
of 8. Jumping directly to count zero missed two accepted probes.
The [native regression](test/scalar_tests.erl) now checks both grouped
reductions and the complete callback count. At High 17 a separate
probe requests 17 fresh elements but stops after the 16th, retaining
the partial callback.

From `properties/` with the pinned oracle and compiled worker, run

```bash
w=../implementations/erlang/worker.sh
families=()
for f in $(python -c 'from differential import FAMILIES; print(*[f for f in FAMILIES if f.startswith(("counted-", "sized-"))])'); do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --seed 1452003 --cases 16 --vary-budget --out /tmp/erl200f.json --worker "$w"
python counted_replay.py reports/counted-replay.json --worker "$w"
python counted_replay.py reports/counted-replay-shrunk.json --all-histories --worker "$w"
# Deliberate truncation. Expect a nonzero exit.
python differential.py --family counted-continuation --cases 12 --control --seed 1452008 --vary-budget --out /tmp/erl200ctrl.json --worker "$w"
python recheck.py /tmp/erl200ctrl.json --replay --check-fixed --worker "$w"
```

The 18 families matched on all 288 fresh programs. Replay checks cover
changed and removed predicates, narrowed bounds, shorter and longer
counts, truncated suffixes and wrong choice types. All 128 unshrunk
inputs and 64 minimized inputs matched, including the latter's full
histories. The control reduced the continuation limit from 16 to 15.
Seven of twelve programs exposed the missing draw. With the control off,
all twelve programs and the reduction matched, including twelve failure
replays and twelve changed predicates.

## IP addresses and UUIDs

`hegel_gen:ip()` generates an IPv4 or IPv6 tuple for OTP's inet functions.
Use `ipv4/0` or `ipv6/0` to choose the address family.
`hegel_gen:ipv4({192,0,2,254},31)` accepts a canonical network
and includes both endpoints. `hegel_gen:uuid()` returns 16 non-all-zero
bytes. Use `hegel_gen:uuid(undefined,true)` for a separate nil branch or
`hegel_gen:uuid(4,false)` to set version and variant bits. The supported
versions are 1 through 5.

The [tests](test/scalar_tests.erl) check the eleventh IPv4 draw from
[F178](https://yrashk.com/aufheben/findings.html#F178), generated bounds
and a replay combining a 121-bit IPv6 field with nil and unrestricted
UUIDs. Changing the failure to a passing check makes the tape stale.
General address shrinking remains unverified.

From `properties/` with all three workers compiled, run

```bash
export MIX_ENV=dev
python differential.py --family ipv4 --family ipv4-boundaries --family ipv6 --family uuid \
  --cases 48 --vary-budget --seed 1452046 --out /tmp/beam-addr204.json \
  --worker ../implementations/erlang/worker.sh
python report_matrix.py reports/{sbcl-addresses-before,ocaml-addresses-before,rust-addresses}.json \
  /tmp/beam-addr204.json --out /tmp/beamaddrjoint204.json \
  --worker erlang ../implementations/erlang/worker.sh \
  --worker elixir ../implementations/elixir/worker.sh \
  --worker elixir-adapted ../implementations/elixir/adapted/worker.sh
```

All three paths matched the 192 fresh programs and 774 saved histories
each, including six reduced mutation witnesses.

### Byte strings and Unicode scalars

`hegel_gen:binary(255,257)` generates a binary with inclusive byte
bounds. `hegel_gen:text(2,8)` draws UTF-8 text with inclusive scalar
bounds. Supply a third argument for a specific alphabet.
`hegel_gen:characters(#{codec => ascii, exclude_characters => <<"0">>})`
draws one scalar. Codecs are `ascii`, `latin1` and `utf8`. Other filter
keys are `min_codepoint`, `max_codepoint` and `include_characters`.
The generator skips surrogates without enumerating the Unicode domain.
Standalone replay checks the choice type, size and alphabet. General
shrinking for binary and text choices remains open.

From `properties/` after building the Erlang and both Elixir workers,
regenerate the two varied-budget samples and compare all three paths.

```bash
families=()
for name in binary byte-lengths byte-plateau string-boundaries alphabet alphabet-order text unicode unicode-seams character-filters; do
  families+=(--family "$name")
done
python differential.py "${families[@]}" --cases 48 --vary-budget --seed 1452052 \
  --out /tmp/beamel205.json --worker ../implementations/elixir/worker.sh
python differential.py "${families[@]}" --cases 48 --vary-budget --seed 1452053 \
  --out /tmp/beamer205.json --worker ../implementations/erlang/worker.sh
python report_matrix.py /tmp/{beamel205,beamer205}.json --out /tmp/beamjoint205.json \
  --worker erlang ../implementations/erlang/worker.sh \
  --worker elixir ../implementations/elixir/worker.sh \
  --worker elixir-adapted ../implementations/elixir/adapted/worker.sh
```

All three paths matched 960 of 960 histories each on OTP 28 and Elixir
1.19.7. Each verifier matched 707 runs, 24,237 callbacks and 198
additional replays, skipping 32 runs.

Each worker also matched 320 standalone failure probes across the ten
families, including raw and compressed envelopes. For every nonempty
tape the worker must reject a replay missing its final choice. The
native tests also replay a two-choice property containing a non-UTF-8
binary and a string with NUL and a supplementary scalar. With a passing
predicate on the same inputs, Erlang raises `hegel_stale_reproduction`
and both Elixir frontends return `:ok` without reporting a failure.

```bash
python address_replay.py reports/clojure-sized.json --out /tmp/beam-sized-replay.json \
  --worker erlang ../implementations/erlang/worker.sh \
  --worker elixir ../implementations/elixir/worker.sh \
  --worker elixir-adapted ../implementations/elixir/adapted/worker.sh
```

### Floating choices

`hegel_gen:float()` retains the upstream finite interval from −1 million
to 1 million. Use `hegel_gen:float(Low,High)` for custom bounds. The native
extension `hegel_gen:float(32,undefined,undefined)` selects an unbounded
binary32 draw. Width 64 is also supported. To draw from an open interval,
use `hegel_gen:float(Width,Low,High,ExcludeMin,ExcludeMax)`. Each true flag
moves its finite endpoint inward by one representable value at that width.
Excluding zero skips both signs. OTP 28 represents finite results
as floats and this API returns `{ieee,Bits}` for NaNs and infinities. A
binary32 result can be finite even when the original binary64 choice
exceeds the binary32 range. The tape stores all 64 original bits.

With OTP 28.5.0.9 the worker matched all 288 varied-budget float histories
at seed 1452093 (32 per family), 864 standalone replay probes, 36 paired
boundary checks and the frozen suite of 739 runs, 25,261 callbacks and
198 failure replays. Run `./test.sh` for native and frozen checks. The
child VM seed test may need extra startup time on busy machines. Its
isolated rerun uses `eunit:test({timeout,180,fun hegel_tests:env_seed_reproduces_draws_test/0})`.
These checks do not cover general float shrinking.

### Unused text on replay

V1 text declares a count of 32-bit words. Replay accepts a complete
unused text field containing a surrogate or a value above U+10FFFF.
A text draw cannot consume that field. Truncated words invalidate the
tape even when unused. The worker passed 812 scalar replay checks with
`python scalar_replay.py --cases 16 --seed 1452225` and its `--worker`
path from `properties/`.

### Cloned streams

`hegel:clone(TC)` creates a child handle scoped to the current callback.
Further draws on the child leave the parent's next choice unchanged.

```erlang
P = fun(TC) ->
    Child = hegel:clone(hegel:clone(TC)),
    X = hegel:draw(Child,hegel_gen:integer(0,20)),
    X >= 5 andalso error({found,X})
end,
#{failures := [#{reason := {found,5},blob := Blob}]} =
    hegel:run(P,#{seed => 7,test_cases => 32,print_blob => false}).
```

Use `hegel:reproduce(P,Blob)` to raise `{found,5}` again. A passing change
to the predicate raises a stale reproduction error. The worker records
the completed passing callback for comparison. Set `shrink => false` to
retain the initial failure. The portable checks exercise nested integer
and Boolean draws, empty children, siblings and interleaving. Shrinking
covers one or two integers at the end of a chain, or two root children
created before drawing one integer from each. A pair in one child
requires identical bounds or two zero-based intervals. Siblings can
use separate signed bounds. Other multi-child shrink schedules remain
open.

From `properties/` after building the worker, run

```bash
w=../implementations/erlang/worker.sh
families=()
for family in clone-{streams,failures,cancellation,interleaved,idle-chain,shrink,window,offset-window,unsigned-seam}; do
  families+=(--family "$family")
done
python differential.py "${families[@]}" --seed 1452146 --cases 16 --vary-budget \
  --out /tmp/erl-clones214.json --worker "$w"
python recheck.py /tmp/erl-clones214.json reports/java-streams{,-before}.json \
  --replay --check-fixed --worker "$w"
python clone_replay.py reports/swift-clones.json --worker "$w"
```

All 144 fresh programs matched. With the two Java reports the worker
matched 576 generated inputs, four reductions, 383 independent failure
replays and 383 changed predicates. The Swift report supplied 1,569
replay edits, including 76 reordered schedules.
A second generation campaign using `--seed 1452147 --cases 64`
matched all 576 varied-budget programs.

#### Pairs and siblings

The [native tests](test/scalar_tests.erl) exercise a two-level chain
whose second integer cannot exceed nine. When the sum must reach 25,
the reduced pair is 16 and 9. Another case creates two children and
draws from the second one first. Their ranges are near opposite sides
of zero at magnitude 2²⁵⁵. The final callback sees −2²⁵⁵ then 2²⁵⁵ + 7.
The tape stores these values in child creation order.

From `properties/` with the pinned oracle, run

```bash
w=../implementations/erlang/worker.sh
families=()
for f in $(python -c 'from differential import FAMILIES; print(*[f for f in FAMILIES if f.startswith(("clone-pair","clone-sibling"))])'); do
  families+=(--family "$f")
done
python differential.py "${families[@]}" --seed 1452571 --cases 12 --vary-budget \
  --out /tmp/erl257.json --worker "$w"
python recheck.py /tmp/erl257.json --replay --check-fixed --exact-blob --worker "$w"
python recheck.py reports/java-clones.json reports/clojure-clones-before.json \
  --replay --check-fixed --worker "$w"
```

The 17 families matched 204 histories, 147 exact failure replays and
147 changed predicates. The two saved reports matched 936 generated
programs, one reduction, 657 replays and 657 changed predicates.
Another generation run with `--seed 1452579 --cases 32` matched all
544 varied-budget histories.
