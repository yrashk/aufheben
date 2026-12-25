# Maintaining Kotlin

Use Kotlin/JVM 2.1.21 and JDK 21. Only the worker and corpus verifier
need Gson 2.11.0. Run these commands in `implementations/kotlin`.

```sh
./test.sh
export GSON_JAR="$PWD/build/gson.jar"
curl -fsSL https://repo.maven.apache.org/maven2/com/google/code/gson/gson/2.11.0/gson-2.11.0.jar -o "$GSON_JAR"
kotlinc Aufheben.kt Worker.kt Verify.kt -cp "$GSON_JAR" -include-runtime -d build/worker.jar
java -cp "build/worker.jar:$GSON_JAR" aufheben.VerifyKt ../../fixtures/fixtures.json ../../fixtures/extra.json
```

The three example programs printed `Passed`. The changes in the manual
produced `[10]` and `[5]`. The changed mirror calculation produced
`[1, 0]`. Tests exercise replay, incompatible bounds and types, signed
limits, compressed input, the initial packet of seed 275 and an invariant
over 256 dependent trials. The standalone corpus verifier matched 232
complete generation traces, then replayed 116 scalar failures with a
changed threshold and incompatible bounds as controls. It skipped 174
other programs. Final replays do not establish agreement on shrink steps.

Run `./worker.sh` for JSON lines. For a separate fresh comparison, activate
the pinned [oracle](../../properties/README.md) environment and run

```sh
PYTHONPATH=../../properties python compare.py
```

The comparison matched 150 generation traces. Ten program shapes each
ran with five seeds at budgets 1, 3 and 10. These include signed bounds,
the maximum unsigned seed, Boolean and integer tuples, rejection,
dependent intervals and counted draws. This is a limited comparison.

## Known boundaries

The callback accepts a deterministic Boolean predicate and shrinks
individual choices toward zero by bisection. The callback is synchronous.
It propagates exceptions and does not coordinate suspension. Its reduction
order can differ from libhegel. Removing interior choices and joint reductions during shrinking are open.

The worker rejects unsupported shrink schedules. Replay covers integer and Boolean choices with current
integer subtype 10, including compressed recordings. Other types and
legacy integer subtypes remain open. Above 8192 uncompressed bytes, JVM zlib can produce different compressed bytes. Signed integers use Long or BigInteger and seeds use ULong. Float
generation and stateful testing remain
outside the current API. No native rankings should be inferred from these
manual checks.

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

## Count changes after ten valid trials

Kotlin/JVM 2.1.21, OpenJDK 21.0.13 and Gson 2.11.0. The native suite and
the three examples passed. Both manual mistakes printed failures at [10]
and [5]. Replaying AAEAAAAACgEAAAAF returned [5] before the delivery repair
and Passed afterward. The callback regression also fails on the eleventh
packet at seed 898, then passes on its recording after changing the sum.
The verifier above now matches 290 full histories including the 58
dependent runs and 116 final replays with controls. It skips 116 list
programs. compare.py retained 150 exact traces.

The worker now executes counted sums with shrink disabled, including four
confirmations and a final replay. The copy scheduler handles scalar spans
and the supported tuple and branch compositions. The public callback API
has no general labelled-span or rejection interface. Tests cover a copied
count that extends a packet and another that leaves unread choices. See
[the generated histories](../../properties/README.md#copying-a-count).
The historical recheck retains seven errors outside Long bounds. General
list sampling, wider integers and exact failure reduction remain open.

## List markers and nested sequences

Kotlin/JVM 2.1.21 with JDK 21.0.13 and Gson 2.11.0. Reran the commands
above and the edition 2 examples. Both passed, both mutations failed at
[10] and [5], and AAEAAAAACgEAAAAF failed before repair and passed after.
The verifier now compares 348 full generation histories and 174 final
replays with changed predicates and invalid bounds. The 58 skipped
generation histories all require list shrinking. The public callback
reduces choices locally, but the worker still rejects those searches.

Tests.kt checks nested bounds, an edited forced marker, a shortened tape,
an incompatible ordinary marker and a repaired sum on the same recording.
A trial with no choices stops after one successful invocation. Integer
elements still require Long. The worker computes list sums with BigInteger.
Public element blocks are grouped by their JVM class for copy selection.
The worker has explicit structural labels. Arbitrary callback groupings
and exact public shrink order remain open.

## Single integer search

Reran the edition 2 tasks with Kotlin/JVM 2.1.21, JDK 21.0.13 and Gson
2.11.0. Both passed. The suggested mistakes failed with [10] and [5].
The delivery recording AAEAAAAACgEAAAAF failed before repair and passed
afterward. Tests.kt also checks sign reversal, cached probes and a start
at Long.MIN_VALUE. The verifier now matches 464 full traces including 116
scalar failures, plus 174 final replays and their controls. It still
skips 58 list shrink schedules.

The exact worker search covers one integer or affine draw in Long range.
The public runner uses the same search for a single integer choice with
a Boolean callback. It does not expose worker observation metadata or
the same confirmation schedule. Multiple choices still use local reduction.
See the [tie probes](../../properties/signed_tie_history.py) for asymmetric
bounds, rejection, both signs of a scale and a changed failure window.

## List shrink histories

Kotlin/JVM 2.1.21, JDK 21.0.13 and Gson 2.11.0. The verifier commands
above compare all 522 corpus traces and 174 separate final replays with
predicate and bound controls. Both manual tasks passed. The two mistakes
failed on [10] and [5]. The delivery recording AAEAAAAACgEAAAAF failed
before repair and passed after it.

Tests.kt checks the public fixed pair and variable list on seed 1 with
16 trials, threshold 9 and ceiling 12. The minimum [2, 7] passes after
raising the threshold to 10. It also checks the four-choice prefix from
the [cap regression](../../properties/list_cap_history.py) in both modes.
A repeated interrupted draw remains observable even when it consumes the
same slots.

The search targets one list of homogeneous nonnegative Long choices
starting at zero, with variable length or a fixed pair. Other public
shapes use local reduction. Empty initial lists, nested lists, signed
elements and larger fixed vectors have no general exact worker search.
The public runner has no worker metadata or confirmation schedule.
The improvement cap is 500. Wall-clock limits are not modeled.

## Signed singleton lists

The worker now routes fixed one-element lists to the same IntegerSearch
as the public reducer. Larger signed lists still lack exact reductions.
Kotlin/JVM 2.1.21 and OpenJDK 21.0.13 passed the commands above with
522 traces, 174 final replays with controls and zero skips. Both edition
2 examples passed. The first-digit parser failed with [10] and the
strict delivery threshold with [5]. The recordings were
AAEAAAAACgEAAAAK and AAEAAAAACgEAAAAF respectively.

## Signed pair histories

Aufheben.kt shares the scalar magnitude order and uses BigInteger for transfers.
For fixed pairs with equal bounds spanning zero, check interrupted
deletions, sign changes, redistribution and zero probes after either
coordinate changes. Variable lengths remain outside this evidence.

Kotlin 2.1.21 passed Tests and Verify with 522 traces and 174 replays.
The two changed examples failed on [10] and [5].
Both edition 2 manual tasks passed before mutation.

## Signed pair pass order

Both edition 2 examples passed before mutation.
Kotlin 2.1.21 passed Tests and Verify with 522 traces and 174 replays.
The date and delivery mutations failed at 10 and 5 respectively.
AAEAAAAACgEAAAAF reproduced the delivery defect and passed after repair.

The worker can expose a rejected callback on explicit replay with
`observe_rejection: true`. Ordinary failure replay still treats a
rejection as nonreproduction. The [pass-order law](../../properties/signed_pair_passes.py)
covers fixed homogeneous signed pairs. Nested pairs and changes in the
number of draws during an inspection remain outside this evidence.

## Copied tuple interiors

Kotlin 2.1.21 passed the edition 2 Days and Delivery examples and
`sh test.sh`. Keeping one digit failed at 10 and the strict discount
failed at 5. Replaying AAEAAAAACgEAAAAF reproduced the latter and
passed after repair. Verify matched 522 traces and 174 controlled replays.

At seed 1, budget 11, two pairs with first entries from 0 through 1
and final entries from 0 through 0 and 1 through 2 expose the repair.
A copied zero becomes 2 in the second interval. A saved zero remains
invalid there. The [copy checks](../../properties/diffuse_copy.py)
cover fixed tuple shapes and Long ranges. They do not establish
general repair behavior for changing types or lengths.

## Forced product replay

Kotlin 2.1.21 passed the Days and Delivery examples, Tests and Verify
with 522 traces and 174 replays. The manual mutations failed at 10 and
5. AAEAAAAACgEAAAAF reproduced the discount error and passed after
repair. The worker matched all 80 forced_product.py requests at seed
1497001 and all eight mapped_replay.py steps on 29 programs. Replay
windows compare displayed tuple fields lexicographically. Arithmetic
for mapped leaves remains limited to Long. These checks do not extend
tuple shrinking.

## Wide affine products

Kotlin 2.1.21 on JDK 21. `sh test.sh` and the verifier command above passed with 522 traces and 174 controlled replays, zero skipped. Days and Delivery passed. Keeping the first digit failed at 10. Moving the threshold failed at five, including replay on AAEAAAAACgEAAAAF. The repaired replay passed.

Seed 1499001 of `properties/wide_flag_runs.py` matched 60 requests. The comparison covers integer and Boolean tuple leaves. Arbitrary heterogeneous comparisons and general product shrinking remain outside this check.

## Integer distribution tails

Kotlin 2.1.21 and JDK 21 with Gson 2.11.0 passed Tests, Days,
Delivery, Positions and Verify. The combined build included all five
entry points and separate copies of the two manual mutations.
Keeping one digit failed at 10. Moving the discount boundary failed at
5. AAEAAAAACgEAAAAF reproduced the latter and passed after repair.
Verify matched 522 traces and 174 final replays with controls.

From properties run
`python shifted_tail.py --seed 1501633 --worker kotlin 'sh ../implementations/kotlin/worker.sh' --out /tmp/tail.json`.
The negative long interval in row 3 differed at the first random draw.
Tests.kt repeats the failure with one case at seed 15483723, checks
−140737488371052 and replays the blob with a repaired predicate.
Both tail seeds matched after isolating the exponent. The wider
tail_sweep.py seeds 1501777 and 1501973 matched all 502 distinct
programs. Both builds matched 1,143 archived rows with 1,128 distinct
inputs. This does not establish correctly rounded logarithms in general.

## Raw integer widths

Kotlin 2.1.21, JDK 21 and Gson 2.11.0 passed the commands above.
Verify matched 522 full traces and 174 final replays with controls,
skipping none. All three examples passed. Keeping only the first digit
failed at 10 with AAEAAAAACgEAAAAK. Using a strict greater-than discount
failed at 5 with AAEAAAAACgEAAAAF. Tests.kt checks both repaired predicates.

At seed 42, the BigInteger interval from 2^191 through 2^191 + 65537
first gives offset 350. The failing threshold shrinks to offset 100.
Tests.kt replays the blob with both predicates, refuses narrowing to Long,
widens a small recording and checks 128 dependent trials.

From properties run
`python width_switch.py --seed 1512101 --worker kotlin ../implementations/kotlin/worker.sh --out ../.venv/switch.json`.
Repeat with 1512257. Both matched all 60 requests. The JSON adapter
supports wide integer and affine leaves. Its counted and
specialized list generators still require Long bounds. General mixed
shrink schedules and arbitrary-precision list search remain open.

## Dependent integer widths

The worker now uses the public BigInteger overload for all three
dependent draws. Tests.kt checks a first callback at seed 2 whose
derived bounds fit signed 128 bits and whose parent bounds do not.
The saved tape reproduces the predicate and passes its inverse.

Kotlin 2.1.21 on JDK 21 passed the commands above including 522 traces
and 174 final replays with controls. Days and Delivery passed. The
one-digit change failed at 10 and the strict discount failed at 5.
From properties run dependent_switch.py with the same worker options
as width_switch.py and seeds 1513101, 1513257 and 0. All 121 requests
matched. Both older dependent histories matched 140 rows. General
dependent shrink schedules remain unverified.

## Floating-point replay

On Kotlin 2.1.21, JDK 21 and Gson 2.11.0, the commands above passed
522 generation traces and 174 final replays with controls, zero skipped.
Days and Delivery printed Passed. Keeping one digit produced 10 and
changing the discount to a strict inequality produced 5. Replaying the
discount blob reproduced 5 and passed after restoring the predicate.
Tests.kt also checks a raw float tape, changed predicates and domains,
wrong tags, cancellation, width changes and unequal neighboring steps.

From properties, run `python check_kotlin_floats.py` with GSON_JAR still
set. [Both cohorts](../../properties/reports/kotlin-floats.json) matched
3,302 replay steps across 14 laws. All 240 generation and shrink requests
in the two mixed campaigns still reported worker errors. The public
replayFloat call requires a supplied tape. These results predate
float sampling and shrinking. Arbitrary nonnumeric tuple predicates remain open.

## Floating-point generation

The new floating call supports generation and replay. replayFloat
remains available for supplied tapes. Native Kotlin 2.1.21, JDK 21 and
Gson 2.11.0 passed test.sh, including 128 generated bounded pairs, the
hidden raw donor regression, a deliberately failing property and
changed-predicate replay. The verifier matched 522 traces and 174 final
replays, zero skipped. Days and Delivery passed. The manual defects
failed at 10 and 5. Replaying the delivery tape failed before repair
and passed after repair.

From properties run `python check_kotlin_floats.py` with GSON_JAR set.
[Updated comparisons](../../properties/README.md#kotlin-float-generation)
retain the previous results. Float sampling matched 1,404 distinct
requests at budgets 1 to 64. The 16 passing searches matched before
the shrinker was added. The 224 failures are retained in that report.

## Scalar float shrinking

On Kotlin 2.1.21, JDK 21 and Gson 2.11.0 the standalone verifier
matched 522 traces and 174 final replays, zero skipped. Both manual
examples passed. The one-digit and strict discount changes produced
10 and 5. The delivery tape failed before repair and passed after it.
Tests.kt checks both zero ceilings at both widths, a midpoint hidden by
rounding, a changed predicate and the large-magnitude rejection.

Run `python check_kotlin_floats.py` from properties after the worker
build. [Current results](../../properties/README.md#kotlin-scalar-float-shrinking)
include all 224 former errors, the 16 passing searches and 168 F520 steps.
A local mutant that skipped negative zero in FloatSearch.attempt still
replayed the winner. The positive-ceiling control caught it at trace
index 9, where −0.75 replaced −0. The test uses seed 0, budget 2,
width 32 and lower bound −0.75.

Limit the reducer to one finite float below 2⁵³ in absolute value.
Use shrink = false to keep the first failure outside this scope.
Compound float shrink schedules and nonfinite searches remain open.

### Mixed tuple order (F533)

On Kotlin 2.1.21 and JDK 21, the commands above matched 522 full traces
and 174 final replays with controls. The native suite and both edition 2
tasks passed. The first-digit parser failed on day 10. Strict discount
eligibility failed at five items. Replaying AAEAAAAACgEAAAAF reproduced
that defect and passed with inclusive eligibility restored.

From properties run `python check_float_product.py --worker kotlin 'sh ../implementations/kotlin/worker.sh'`.
All 712 checks matched. Substituting BigDecimal.valueOf for the exact
conversion changed 30 of 108 primary mixed-order verdicts. See the
[reports](../../properties/README.md#mixed-tuple-order-f533).
The comparator is worker code. These checks do not cover general product
generation, shrinking or nonnumeric ordering.

## Scalar improvement limit (F538)

Ran sh test.sh and both edition 2 mistakes. Parsing one digit failed
at day 10. Strict discount comparison failed at five items. Replaying
AAEAAAAACgEAAAAF failed and then passed after restoration. With the
worker jar rebuilt and GSON_JAR set, run
`python check_subnormal_shrink.py --worker kotlin 'sh ../implementations/kotlin/worker.sh'`
from properties. The scalar limit stops 2,689 attempts at the 500th
accepted change. Stall timing and multi-choice shrinking remain separate.
