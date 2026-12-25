# Maintaining Lua

Tested with Lua 5.4.8 on Linux x86-64. Use a standard 64-bit Lua build.
Only the protocol tools need [dkjson 2.8](https://dkolf.de/dkjson-lua/).
The last command uses the pinned Python oracle environment.

```sh
cd implementations/lua
lua test.lua
lua verify.lua
lua examples/slot.lua
lua examples/pages.lua
lua examples/mirror.lua
sed 's/% 10 + 1/% 10/' examples/slot.lua | lua -
sed 's/(rows + 9)/rows/' examples/pages.lua | lua -
sed 's/n + 1 - i/n - i/' examples/mirror.lua | lua -
PYTHONPATH=../../properties python compare.py
```

All three programs pass. The changes produce failures at position one,
one row and the pair (1, 1). By default the public runner stops at the first failure.
It replays raw and compressed integer and Boolean choices and drops unused
suffixes. Callback exceptions propagate. General nested shrinking remains open. The runner tries
five equal-domain copy mutations after ten passing cases. The span groups
include nested generators and empty ranges. The protocol handles tagged
unsigned seeds and signed 64-bit integer bounds. Affine arithmetic uses
Lua's fixed-width integer operations.

Run `lua implementations/lua/worker.lua` from the root. Errors identify
unsupported requests, including nested shrink traces.
The comparison checks 15 programs at budgets 1, 2, 9 and 10 against the
pinned engine. All 60 traces matched. Two further regression searches check a probability
near one at budget one and a dependent draw on the eleventh trial. Both
matched, including the full-precision probability and unsigned seed. It also checks four recorded integer
failures before and after raising the threshold. The eight replays matched
the expected witnesses, verdicts and blobs. These checks cover scalar
integers, Booleans, weighted Booleans, filters, rejection exhaustion,
constants, sampling, affine transforms, dependent draws, branches, tuples
and counted packets. They leave longer compound searches and other
program families unverified.

The standalone checker reads `fixtures.json` and `extra.json`. It compares
522 integer, Boolean, dependent and list traces, including 116 integer
and 58 list failure searches. It replays those 174 final blobs separately.
See [filtered list search](#filtered-list-search) for the current limits.
The copy pass follows the order of [Julia's generation loop](../julia/src/generation.jl).
The wide-tail calculation uses [SunPro's polynomial](LICENSE.expm1)
to preserve low bits when rounding large choices.

## Changing an integer formula during replay

The inflater checks the zlib header, stored, fixed and dynamic blocks,
distances and Adler-32. It reads one stream with at most one MiB of output.
The verifier retained 232 generation runs, 116 replays and 174 skips.
Run test.lua to exercise both missing and corrupt checksums.

From properties, run projection_replay.py with this worker and
`--subset rejected` to compare an accepted multiple with the same
choice mapped one unit higher. Both manual exercises and their
documented mutations were checked alongside the worker.

## Declared and unread records

From properties, run projection_replay.py with --tails --seed 1473413
and this worker. All ten histories passed, including the changed predicate
and truncated clone control. The two manual examples passed and both
documented mistakes failed. The verifier retained 232 generation traces,
116 final replays and 174 skips.

The decoder validates declared records through clone depth 100. It skips
bytes beyond the root count and canonicalizes consumed signed integers.
Unsupported choices retain their positions and cannot satisfy a draw.
Reading an unused clone does not provide a public clone generator.

## Single-integer reduction

Lua 5.4.7 with dkjson 2.8 on Debian x86-64 passed the standalone commands
above, including the rejection, shrink cache and replay regressions.
The edition 2 exercises passed. The mutations failed at position one
and one row. The manual recording failed with the broken pages function
and passed after repair. The optional `shrink=true` requires a stable
single integer draw. The observer receives generation, five confirmation
callbacks marked unreported, uncached shrink attempts and final replay.
`index` counts only generation callbacks. Arbitrary-size ranks, changing
draw shapes and compressed compound output remain open.

See the [anchored history commands](../../properties/README.md#filtered-distances-from-a-nonzero-endpoint).
The two minimal probes in compare.py bring its total to 64 searches
and eight replay verdicts. From properties, use the same Lua worker
argument with filtered_history.py at seeds 1473801 and 1473923, and
affine_history.py at 8423181 and 8423189. Both [filtered](../../properties/reports/lua-filtered-history.json)
[batches](../../properties/reports/lua-filtered-history-fresh.json) matched
108 requests apiece. Both [affine](../../properties/reports/lua-affine-history.json)
[batches](../../properties/reports/lua-affine-history-fresh.json) matched
85 apiece. These are reruns of existing histories. Do not sum them into
the matrix. The [scalar tape report](../../properties/reports/lua-scalar-matrix.json)
uses scalar_matrix.py with its default seed and count.

## List schedules

With Lua 5.4.7 and dkjson 2.8 the two manual exercises passed, both
mistakes failed and the pages recording changed from fail to pass after
repair. The standalone tests check marker replacement, missing forced
and ordinary stops, rejection counts and compressed compound round trips.
The 65th search in the comparison tests empty element spans at budget 11.
The worker groups nested generators by structure. Public list callbacks
use function identity. Independently created closures can group differently.
Nested list shrinking, arbitrary precision sums and exact compression beyond
one short block remain open. See the [list campaigns](../../properties/README.md#list-schedules).

## Wide list sums

Lua 5.4.7 matched 67 searches and 12 replay verdicts in compare.py.
Both edition 2 examples passed and their mistakes failed. The broken
pages predicate failed the saved row and the repair passed it. The
standalone counts were unchanged. For integer lists the worker tracks
signed carries and adds residues without wrapping. Individual elements,
divisors and thresholds still require native integers. This does not
extend the counted packet or affine arithmetic. See the
[precision filter](../../properties/README.md#list-exhaustion).

## Confirmed packet totals

Lua 5.4.7 with dkjson 2.8. lua test.lua and lua verify.lua passed.
The verifier matched 464 generation traces and 174 final replays with
58 generation skips. Both edition 2 examples passed. The mutations
failed at slot one and one row. Replaying AAEAAAAACgEAAAAB failed with
truncation and passed after repair. The worker now confirms an unshrunk
counted sum on four decoded tapes, followed by a final callback. The
regression changes the threshold on the recorded packet. This does
not provide general counted shrinking.

## Filtered list search

Lua 5.4.7 and dkjson 2.8. Reran the commands above. The edition 2
examples passed. Their mistakes failed at slot one and one row. The
mirror mutation failed at (1, 1). Replaying AAEAAAAACgEAAAAB failed
under the broken pages calculation and passed after repair.

The verifier matched all 522 generation and shrink traces with 174
separate final replays. Each recording also passed after changing
the threshold and failed to decode into incompatible bounds. compare.py
matched 67 searches and 12 replay verdicts. test.lua checks fixed pairs,
filtered transfer, exception propagation, 61 rejected attempts and 57
interruptions on the first filtered transfer example.

The public runner and worker share the Lua list search. It covers a
single variable list or fixed pair of homogeneous integer choices with
lower bound zero and upper bound at most 2⁶² − 1. Empty initial failures,
other fixed lengths, nested and signed lists remain unsupported for
general shrinking. The search caps improvements at 500. Wall-clock
timeouts and arbitrary-size elements remain open.

## Signed pair search and rejection observation

Fixed lists of two integers now also support identical bounds spanning
zero from −2⁶⁰ through 2⁶⁰. Variable signed lists, arbitrary sizes and
changing draw shapes during shrinking remain open. The worker accepts
`observe_rejection: true` on replay to return the public callback's reject
verdict and tape. Ordinary replay still reports nonreproduction.

On Lua 5.4.7 and dkjson 2.8 the commands above passed 522 traces, 174
final replays, 67 searches and 12 replay verdicts. Both edition 2 tasks
passed and both mutations failed on one. The broken pages calculation
failed again on AAEAAAAACgEAAAAB and the repair passed. test.lua checks
all three replay verdicts and the separate sign and individual inspection
regressions at trace indices 13 and 119. See the
[filter experiment](../../properties/signed_pair_relax.py).

## Forced Boolean replay

Lua 5.4.7 and dkjson 2.8. `lua test.lua` and `lua verify.lua` passed with 522 generation traces and 174 replays, zero skipped. Slot and pages passed. Dropping the final increment failed at position 1 and rounding down failed at one row. Replaying AAEAAAAACgEAAAAB failed then passed after repair.

Seed 1497001 of `properties/forced_product.py` matched 80 replay requests, including edited integer slots and missing forced tails. The tuple window comparison covers nested integer and Boolean products. Mixed float and text ordering remains unverified.

## Wide projections and overlapping integer pools

Lua 5.4.7 with dkjson 2.8. `lua test.lua` and `lua verify.lua`
passed, including 522 traces and 174 replays with no skips. Both
manual examples passed. Removing the final increment failed at 1.
Rounding down failed on one row. The saved case AAEAAAAACgEAAAAB
failed then passed after repair. The worker matched 60 wide flag
replays at seed 1499001. A separate comparison against Python integers
checked 2,500 projections, comparisons and residues at seed 1499441
with coefficients up to 400 bits. Raw inputs and divisors remain
limited to signed Lua integers.

The 96 fresh generation requests at seed 1499351 exposed an extra
copy of 2147483647 in the narrow pool. The one-draw regression uses
seed 45. All 84 historical pool programs now match, up from 67.
Run `python wide_flag_runs.py --worker lua 'lua ../implementations/lua/worker.lua' --out /tmp/flags.json`
from properties.

### Mixed signed and unsigned replay

Lua 5.4.7 and dkjson 2.8. Manual edition 2. Both examples passed.
Removing the last increment failed at position one. Rounding pages down
failed at one row, failed again on AAEAAAAACgEAAAAB, then passed with
the original formula. `lua test.lua` includes a changed-predicate replay
with opposite endpoints at ±2^63 and checks sign transitions through
2^319. `lua verify.lua` matched 522 generation traces and 174 replays
with no skips in its selected families. `PYTHONPATH=../../properties
python compare.py` matched 67 searches and 12 replay verdicts.

From properties run `LUA_WORKER='lua ../implementations/lua/worker.lua'
python -m unittest test_dependent_width`. The replay tests exercise
legacy fixed-width choices and tagged decimal values. Generation beyond
signed Lua integers, divisors larger than a signed word and exact
dependent shrinking remain unsupported. Large recordings above the
8192-byte compressor limit can differ in envelope bytes.

### Signed inverse CDF rounding

Lua 5.4.7 passed test.lua and verify.lua after changing rounding. Both
manual edition 2 examples passed. Removing +1 failed at position one.
Removing +9 failed at one row, reproduced on AAEAAAAACgEAAAAB and passed
after repair. From properties, run `python dependent_round.py --seed 0
--worker lua 'lua ../implementations/lua/worker.lua' --out /tmp/round.json`.
The signed tests preserve odd draws through parity rejection. They
do not cover arbitrary-precision generation or dependent shrinking.

### Tagged divisors

Lua 5.4.7 passed test.lua and verify.lua (522 traces, 174 replays,
zero skipped). Slot and pages passed. Removing +1 failed on position
one. Truncation failed on one row and AAEAAAAACgEAAAAB replayed as
fail then pass after repair. From properties run
`python dependent_modulus.py --worker lua 'lua ../implementations/lua/worker.lua' --out /tmp/modulus.json`.
Tagged divisors now work on scalar, affine and dependent values.
List divisors and raw generation remain machine-width limited.

### Wide list totals

Lua 5.4.7 passed test.lua, verify.lua (522 traces, 174 replays) and both examples. Removing +1 failed at position one and truncating pages failed at one row. AAEAAAAACgEAAAAB reproduced the second defect and passed after repair.

From properties run
`python list_total.py --worker lua 'lua5.4 ../implementations/lua/worker.lua' --out /tmp/total.json`.
Exact replay totals do not extend raw generation beyond a signed word.

## Float replay and numeric slot identity

Lua 5.4.7, dkjson 2.8. Run `lua test.lua` for changed predicates, signed
endpoints, forced replacement, stale types and 128 self-hosted slot checks.
`lua verify.lua` checked 522 supported generation traces and 174 final
replays. These existing corpus counts do not measure float generation.
Both manual tasks passed. Removing the slot increment failed at position
one and dropping the nine-row rounding adjustment failed at one row.
The latter recording AAEAAAAACgEAAAAB fails with the defect and passes
after restoring the calculation.

See the [five replay laws](../../properties/README.md#lua-float-replay)
for exact worker commands and live mutants. Widths 32 and 64 support
replay only. Generation, shrinking, custom magnitude thresholds and
general predicates on mixed float tuples remain unverified or unsupported.

## Generated float streams (F505–506)

Lua 5.4.7 with dkjson 2.8. Run `lua test.lua` for the rejection
schedule, a changed predicate on a generated failure and 512 bounded
generation and replay trials. Run `lua verify.lua` for 554 generation
traces, including 32 float traces, and 174 final replays across fixtures,
extra and oracle/floats. Both manual tasks passed. Dropping the slot
increment failed at one and dropping the rounding adjustment failed
on the one-row recording AAEAAAAACgEAAAAB.

[Campaigns and mutations](../../properties/README.md#lua-float-generation)
supersede the replay-only limitation above. Custom magnitude settings,
general mixed tuple filters and float shrinking remain open. Leave
shrinking off for float properties.

## Scalar float reduction (F507–508)

Lua 5.4.7 with dkjson 2.8. Run `lua test.lua` for opposite decisions on
identical projected failures, negative zero, changed predicates and 64
self-hosted width and threshold variations. Run `lua verify.lua` for
the standalone corpus. Both guide tasks passed. Removing the increment
failed at position one. Removing the rounding term failed at one row.
The positive float example reduced to one, then passed on replay after
the predicate change and reduced to one half on a new search.

[Campaigns and mutation checks](../../properties/README.md#lua-float-windows)
supersede the generation-only limitation. Multiple choices involving
floats, nonfinite and large raw choices, shape changes and full search
scheduling remain open.

## Float tuple replay

Lua 5.4.7 and dkjson 2.8. Both edition 2 examples passed. Omitting the final slot adjustment failed at position one. Rounding pages down failed with AAEAAAAACgEAAAAB.
Run `lua test.lua && lua verify.lua` here. 554 generation traces and 174 final replays passed with no skips.

[Tuple comparisons](../../properties/README.md#float-tuple-replay-repairs) cover 496 replays per tested path.
The protocol compares the decoded callback word. The mutation checks exercise unordered values, integer precision and proper prefixes. These checks do not establish general mixed tuple
generation or shrink parity.

## Scalar and singleton float replay

Lua 5.4.7 and dkjson 2.8. Both edition 2 tasks passed. Omitting the final slot adjustment failed at position one. Rounding pages down failed with AAEAAAAACgEAAAAB.
Run `lua test.lua && lua verify.lua` here. 554 generation traces and 174 final replays passed with no skips.

[Replay checks](../../properties/README.md#scalar-and-singleton-repairs) cover 622 earlier outcomes and 336 new
steps per path. The worker compares integral floats beyond the signed range as exact decimal digits. Rounding a tagged threshold to a double and removing bound validation both break live checks.
The wire protocol does not distinguish exception types on rejected
requests. Exact shrinking at the largest finite value remains open.

## Float span copies

The proposal filter now checks the minimum nonzero magnitude and nonfinite permissions. Removing the magnitude check changes the first raw word at callback 11.
[Both seeds](../../properties/README.md#raw-float-span-copies) matched all 216 steps per path. The probes cover generation and replay only.
Lua passed 554 generation traces and 174 replays with no skips. Slot and Pages passed. Their changes failed at one slot and one row. Run the corresponding worker from properties with check_float_verdict.py as shown in the linked instructions.

### Mixed tuple order (F533)

On Lua 5.4.7 the native tests passed and verify.lua matched 554 generation traces
and 174 final replays. Both edition 2 tasks passed. Removing the slot
increment failed at position one. Rounding pages down failed at one
row. Replaying AAEAAAAACgEAAAAB reproduced the failure and passed with
rounding restored.

From properties run `python check_float_product.py --worker lua 'lua ../implementations/lua/worker.lua'`.
All 712 checks matched. Converting the tagged integer to a double first
changed 18 of 108 primary mixed-order verdicts. See the
[reports](../../properties/README.md#mixed-tuple-order-f533).
These worker checks do not cover general mixed product shrinking,
generation or nonnumeric ordering.

## Scalar improvement limit (F538)

Lua 5.4. Both edition 2 programs and lua test.lua passed. Removing
the slot increment failed at one. Truncating the page count failed on
AAEAAAAACgEAAAAB. Replaying it failed and then passed after restoration.
From properties run `python check_subnormal_shrink.py --worker lua 'lua ../implementations/lua/worker.lua'`.
The scalar limit stops 2,689 attempts at the 500th accepted change.
This does not cover stall timing or multi-choice shrinking.
