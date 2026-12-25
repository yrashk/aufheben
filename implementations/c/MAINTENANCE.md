# C development

Run in this directory with GCC or Clang, zlib 1.2.9+ and json-c 0.18.
The public library and tests need no JSON library.

```sh
make test
make build/worker build/verify
./build/verify ../../fixtures/fixtures.json ../../fixtures/extra.json
cc -O1 -g -fsanitize=address,undefined -std=c11 tests.c hegel.c -lm -lz -o build/sanitize
./build/sanitize
cd ../../properties
python differential.py --vary-budget --cases 12 --seed 334 \
  --family integer --family weighted --family boolean --family probability-edges \
  --family probability-neighbors --family probability-mantissa --family probability-half \
  --out /tmp/c-basic.json --worker ../implementations/c/build/worker
```

The 84 generated programs above matched with Hegel 0.6.1 and core 0.53.8.
At seed 382, 30 cases each of integer-landmarks, integer-tails and
integer-int63 also matched. All 30 signed-endpoints and 30
signed-cardinality programs returned unsupported. The worker accepts
plain signed 64-bit integer and Boolean generation, including weighted
probabilities. Integer draws support even_only, multiple_of and suppress_filter.
Integer and affine requests can include a failure threshold and an optional upper bound.
The standalone verifier
compared draws in 232 scalar generation runs and replayed 116 final
failures, including changed predicates and incompatible bounds. It skipped
174 other runs. It does not check the shrink schedule or choice metadata.

The native suite and sanitizer run passed. The three guide programs
exited zero. Their documented mutations exited one, respectively
reporting zero, one row, and a one-element buffer. Replaying the one-row
recording failed before repair and passed after repair.

A case supports up to 64 signed integer and Boolean choices. Input
recordings can be raw or zlib compressed. Both scalar and compound outputs use zlib when it shortens the body. Raw V1
envelopes are used otherwise. The multi-choice reducer
tries each coordinate's nearest zero then bisects. It drops unused
suffixes and confirms the final failure. It does not reproduce the
reference shrink schedule, regenerate suffixes or guarantee a minimal
result on non-monotone predicates. System math rounding can differ in
the tails.

## Rejecting a generated input

Run `make test build/quota` and `./build/quota`. Seed 7 gives exit 2 after
two accepted and 659 rejected attempts. Setting the last argument to
false gives exit 1 after 50 rejections. The native tests check the
ninth and tenth accepted cases, unsatisfiable inputs, rejection during
shrinking and rejection during replay. The sanitizer run and all three
earlier examples and mutations still passed after adding the filter.
The public result now uses a 64-bit attempt count and adds a rejection
count. Recompile clients that used the previous struct layout.

## Filtering a mapped value

The worker accepts affine programs whose source, coefficients and mapped
range fit signed 64-bit integers. It computes in 128 bits before narrowing.
With the undefined-behavior sanitizer, mapping 2 to 2 × 2^62 − 1 and −2
to −2 × 2^62 produced the two signed limits. Both signs of scale were
tested with an endpoint exceeding the maximum and returned unsupported.
The callback sees the mapped integer while the choice records its source.
Run the filter_budget.py and affine_filter.py campaigns from properties.
The verifier retained 232 generation runs and 116 final replays with 174
skips. All three manual examples passed and their mutations failed.

## Changing an integer formula during replay

The worker now replays signed 64-bit integers and affine maps when both
mapped endpoints fit. Passing ah_replay calls now return the consumed
recording in result.blob. Rejected and invalid cases leave it empty.
The verifier retained 232 generation runs, 116 replays and 174 skips.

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
C still limits the root to 64 choices and inflated data to 900 bytes.

## Compressed stream boundaries

Run projection_replay.py from properties with --frames --seed 1473611
and --seed 1473721. Both batches and the earlier formula and unread
record batches matched. The reader stops after the first complete zlib
stream. A later member cannot complete its choice list or repair its
checksum. The existing input and inflation limits still apply.

The new compressed_replay test failed on a valid first stream before the
change. The suite then passed normally and with -fsanitize=undefined.
Both manual tasks passed, both documented mutations failed, and the
repaired pages function passed on the saved one-row case. The verifier
retained 232 generation traces, 116 final replays and 174 skips.

## Single integer search

The scalar pass schedule applies to failures that drew one integer.
The reducer caches callback outcomes, alternates signs, simplifies bits,
divides and subtracts, then inspects nearby ranks. A pass that improves
the result moves earlier in the next sweep. The five unreported calls
and final replay invoke the public callback. Only generation contributes
to the case and rejection counters. Properties that change draw count
during reduction still lack suffix generation.

Run make test and the verifier above. From properties run
`python filtered_history.py --worker c ../implementations/c/build/worker --out /tmp/c-filtered.json`
and repeat with --seed 1473923. The first schedule matched 108 checks.
The older affine_history.py schedule matched 85. The varied-budget
differential run at 1473961 matched 24 programs each for mapped,
mapped-even, mapped-window, even, divisible, divisible-window,
integer-tag-window, window, negative-window, threshold and descending-map.
The verifier retained 232 generation cases, 116 final replays and
174 skips. Both guide examples passed and both mutations failed.

## Integer lists

GCC 14.2.0 on Debian x86-64 passed make test, the sanitizer command above
and the standalone verifier with json-c 0.18. It checked 290 generation
runs and replayed 174 final recordings under both predicates. The 58
dependent runs remain skipped. Failure replay does not exercise the
original shrink search. Both edition 2 programs passed. Changing 7 to 8
in mirror printed AAEAAAAACgEAAAAA. Removing the rounding adjustment in
pages gave rows=1 pages=0 and AAEAAAAACgEAAAAB. Running each version with
that recording failed before repair and passed afterward.

The worker accepts list generation, threshold replay and failure searches
for fixed pairs with zero lower bound. Sums use 128 bits. The case limit
is 64 ordinary choices plus 65 list markers. Copy attempts apply only to
a single homogeneous list. Other compound reductions use the local
simplifier and exact shrink traces remain open.
See [list exhaustion](../../properties/README.md#list-exhaustion).

At seed 1478251 the first list worker rejected three of 24 boundary
requests. The reduced maximum was 32. With a separate marker allowance,
all 24 passed. The full_list regression replays 129 records occupying
1030 uncompressed bytes. Both guide mutations and changed-predicate
replay retained the outcomes above. Rebuild callers for the larger result.

## Dependent integers

GCC 14.2.0 passed make test and the address and undefined behavior
sanitizer run. The two manual tasks passed. Their mutations returned
one with the original zero-index and one-row recordings. The one-row
replay failed before repair and passed afterward. The verifier compared
348 successful generation runs and 174 final failure replays, skipping
zero runs in fixtures.json and extra.json. It does not compare shrink
traces for those failures. The worker supports signed bounds, filters
and threshold replay on the third draw. Dependent shrink searches and
unsigned bounds above INT64_MAX remain unsupported. See the
[dependent histories](../../properties/README.md#dependent-interval-histories).

## Unsigned choices

GCC 14.2.0 passed make test, the sanitizer build above and the verifier
(348 generation runs, 174 replays, zero skipped). Both guide examples
passed. The mutations returned one at index zero and one row. Replaying
AAEAAAAACgEAAAAB failed before repair and passed afterward. The unsigned
tests check a filtered minimum of 2⁶³, change its threshold, reject a
signed reinterpretation and replay 64 copies of UINT64_MAX. See the
[unsigned histories](../../properties/README.md#unsigned-and-wide-intervals).
List elements must fit a single signed or unsigned 64-bit domain.

## Signed 128-bit intervals

GCC 14.2.0 on Debian x86-64 passed make test, the verifier (348
generation runs, 174 final replays, zero skipped) and the sanitizer
command with -ffp-contract=off. Both edition 2 tasks passed and both
mistakes returned one with the same witnesses as above. The pages
recording failed before repair and passed after. The wide tests cover
the two signed extrema, replay at 2¹⁰⁰ and the reduced rounding case.
The JSON worker supports signed 128-bit scalar and dependent generation
and replay. Failure searches outside the signed and unsigned 64-bit
range are still unsupported by the worker. The public runner uses
coordinate reduction for those larger domains. Exact wide shrink
schedules, arbitrary-size integers and weighted integers remain open.
The result buffer now holds 2060 base64 characters and a terminator.
Recompile callers before using this version.

## Crossing signed 128 bits

GCC 14.2.0 x86-64, C11 with _BitInt extensions and -ffp-contract=off.
The commands above passed, including 348 generation runs and 174 final
replays with zero skips. The sanitizer run and a build of tests.c with
-U__BITINT_MAXWIDTH__ passed. The latter tests the 128-bit fallback only.
The edition 2 mirror and pages tasks passed. Both suggested mistakes exited
one, at column zero and one row. Replaying AAEAAAAACgEAAAAB returned one
before repair and zero after repair.

The public ah_int192 regression generates a failure at 2¹²⁷, replays
it and passes after raising the threshold. Separate checks cover the
two signed 192-bit extrema, a long recording and an invalid choice.
The worker still excludes wide generation with failure thresholds.
Arbitrary precision and exact wide reduction remain open. Rebuild callers
for the enlarged ah_result (2740 base64 characters plus terminator).

## Large origins and small shrink distances

GCC 14.2.0, same commands as above. Both edition 2 tasks passed. The
mutations failed at column zero and one row. AAEAAAAACgEAAAAB failed
with truncation and passed after repair. The sanitizer and native tests
passed, including a rejected odd distance from both signs of 2¹⁹⁰ + 1,
reduction to distance two and a passing replay at threshold three.
The verifier matched 348 runs and 174 final replays without skips.

The worker accepts singleton integer and affine searches with a span
through UINT64_MAX even at a large origin. The rank reducer uses signed
128-bit distances and a separate full-width origin. Larger spans outside
the original 64-bit domain still use public coordinate reduction and
lack worker search support. The earlier 128-bit compiler fallback has
the same span rule within its narrower endpoint range.

## Fixed pair search

With GCC 14.2.0 and json-c 0.18, `make test build/verify build/worker`
passed. Running `./build/verify ../../fixtures/fixtures.json ../../fixtures/extra.json`
compared 348 generation runs and 174 replays with zero skips in its scope.
The callback tests passed under AddressSanitizer and UndefinedBehaviorSanitizer
and with `-U__BITINT_MAXWIDTH__`. The seed-zero pair regression passes at
four valid cases and fails at five after three rejections. The minimum
[7, 9] fails on replay at 16 and passes at 18.

Both edition 2 examples passed. Changing the mirror index to 8 - i
exited 1 with AAEAAAAACgEAAAAA. Truncating pages exited 1 with one row
and zero pages. Replaying AAEAAAAACgEAAAAB exited 1 before repair and
0 afterward. Variable lengths and nonzero lower bounds remain outside
the worker's list shrink support. On an interrupted trial C still runs
the callback with a fallback value for the missing draw. The engine
discards that verdict and only reports the available prefix.

## Filtered windows between multiples

A bounded failure window containing no multiple of the list filter
divisor now runs on any supported list shape. The worker compares the
ceiling and floor of signed quotients without multiplying back. This
does not extend the shrinker to signed or variable lists. See the
[endpoint probes](../../properties/pair_filter_edges.py) for both signs.

With GCC 14.2.0 and json-c 0.18, `make -B test build/worker build/verify`
and the verifier command above passed 348 runs and 174 replays with no
skips. Both edition 2 examples passed. Index 8 - i failed with
AAEAAAAACgEAAAAA and truncated division failed with AAEAAAAACgEAAAAB.
Replaying the one-row case exited 1 before repair and 0 after repair.

## Signed singleton lists

The worker now admits fixed lists of length one for failure searches.
The engine already sends the single integer slot to its scalar reducer.
Signed lists with multiple slots still lack a general reduction schedule.

GCC 14.2.0 and json-c 0.18 passed the test, worker and verifier commands
above. The verifier compared 348 runs and 174 replays without skips.
Both edition 2 tasks passed. The index and rounding mutations exited 1
with AAEAAAAACgEAAAAA and AAEAAAAACgEAAAAB. Replaying the latter
exited 1 with truncation and 0 after repair.

## Signed pairs and rejected recordings

Fixed pairs of signed 64-bit integers now use the pair reducer when
their common interval contains zero. The worker accepts a boolean
`observe_rejection` on replay. With true, it returns the verdict and
the consumed recording from `ah_replay` even for a rejection. Missing
and false flags still produce nonreproduction on a rejected example.
A string flag and an empty blob also returned errors. Variable lengths
and intervals strictly on one side of zero remain outside these pair
passes. During a partial replay the C callback can see a fallback value
for the missing element. The trace reports the interrupted prefix only.

GCC 14.2.0 and json-c 0.18 passed `make -B test build/worker build/verify`,
the verifier command above (348 runs and 174 replays, zero skipped),
and the AddressSanitizer and UndefinedBehaviorSanitizer build above
with `-fno-sanitize-recover=all`. Both edition 2 examples passed.
Changing 7 - i to 8 - i exited 1 with AAEAAAAACgEAAAAA. Truncated page
division exited 1 at one row with AAEAAAAACgEAAAAB. Replaying it exited
1 before repair and 0 afterward.

Both batches of pair-filter-history, pair-health-history,
singleton-history and singleton-stalled retained their original input
digests and scores (326 checks). See the [precision law](../../properties/signed_pair_precision.py)
for cancellation and changed-predicate replay above 2⁵³.

## Fixed tuple generation

GCC 14.2 passed the commands at the top of this file. Verify matched
348 generation runs and 174 replays without skips. The mirror and
pages programs passed. Changing 7 to 8 failed at column zero. Removing
the rounding term failed at one row. AAEAAAAACgEAAAAB failed before
repair and passed afterward. AddressSanitizer and UndefinedBehaviorSanitizer
passed the native suite and the 40 first-seed copy requests on the worker.

From properties run
`python diffuse_copy.py --worker c ../implementations/c/build/worker --out /tmp/copy.json`.
The worker accepts nonempty products through depth 32, 64 choices
and 2048 spans including map wrappers. Integer, affine, Boolean and
weighted Boolean leaves can be combined. Unsupported shapes and tuple
failure windows during generation return errors. The public
callback API does not infer nested generator boundaries.

## Tuple replay and forced probabilities

GCC 14.2 passed `make test build/verify` and Verify matched 348
generation runs and 174 final replays. The mirror and pages mutations
failed on zero and one. Replaying AAEAAAAACgEAAAAB failed before
repair and passed after it. The sanitized worker matched 80 requests
from forced_product.py at seed 1497001. The offline prefix-integers
campaign matched 64 programs including all shorter tuple prefixes.

Tuple replay supports nested Boolean and integer fields, affine maps,
empty prefixes and inclusive lexicographic windows on displayed values.
The generation limits on depth, spans and leaf count still apply.
Tuple failure search remains unsupported. Forced Boolean draws replace
their positions even if the tape has ended. They cannot supply a
subsequent ordinary draw.

## Projection edges

With GCC 14, run `make -B test build/worker build/verify` and
`build/verify ../../fixtures/fixtures.json ../../fixtures/extra.json`.
All 348 generation traces and 174 replays matched. Both manual tasks
passed. Rebuilding copies of mirror with 8 - i and pages with rows / 10
returned 1 at column zero and one row. Replaying AAEAAAAACgEAAAAB
returned 1 with the faulty pages and 0 after restoration.

From properties run
`python projection_edges.py --worker c ../implementations/c/build/worker --out /tmp/c.json`.
Seed 1500011 moved from 0 to 72 matches. With address and undefined
behavior sanitizers the same worker also matched 60 wide_flag_runs,
60 flag_runs and 80 forced_product probes. Changing carry to sum/10
lost 54 exact events. These checks cover tuple images only.

### Wide scalar projections

With GCC 14.2, `make -B test build/worker build/verify` passed, followed
by 348 generation runs and 174 replays using the verifier above. Temporary
copies with `8 - i` and `rows / 10` failed. The second failed at one row
and on AAEAAAAACgEAAAAB. The repaired executable passed that recording.

From properties, run `python cancel_boundary.py --worker c
../implementations/c/build/worker --out /tmp/c-boundary.json`. The same
48 requests passed with the worker built using
`-fsanitize=address,undefined -fno-sanitize-recover=all`. The limb subset
requires 192-bit support. Compilers using the 128-bit fallback cannot
parse that divisor. Scalar projections allocate space per request.
Tuple projections retain their separate 512-digit coefficient limit.

### Divisors beyond the sampler

The scalar worker now handles divisors beyond both compiler widths
with decimal long division. The earlier limb restriction applies only
to the fast path and its wrapping-remainder mutation. With GCC 14.2
the build, 348 generation runs, 174 replays and both manual exercises
passed. The mirror and packing mistakes failed. AAEAAAAACgEAAAAB
reproduced the packing failure and passed after repair.

From properties run `python divisor_edge.py --worker c
../implementations/c/build/worker --out /tmp/edge.json`. The boundary
also passed under address and undefined-behavior sanitizers. Use
`-U__BITINT_MAXWIDTH__` to exercise the 128-bit fallback. Raw input
bounds and list divisors remain compiler-width limited.

## Extended integer checks

GCC 14.2 passed `make -B test build/worker build/verify` and the two
corpora above with 348 generation runs and 174 replays. The edition 2
mirror edit printed AAEAAAAACgEAAAAA and the truncated page count failed
at one row. AAEAAAAACgEAAAAB reproduced that failure and passed after repair.
`giant_tests.c` exercised both signs at 2¹⁰²⁴, a changed threshold and
64-choice recordings at the signed limits and with dense payloads.
Compile with `-DAH_EXTENDED -O1 -fsanitize=address,undefined` and the
same libraries as tests.c. The sanitizer run passed, as did tests.c with
`-U__BITINT_MAXWIDTH__`. This compiler produced inconsistent results at
-O2 when a test formed both bounds inline from a sign and 1088-bit base.
The regression materializes its bounds separately. Prefer integer shifts
for the largest finite double's integer value. A direct cast of that
floating constant produced wrong wide comparisons on this toolchain.
From properties run `python giant_translation.py --worker c ../implementations/c/build/worker --out /tmp/giant.json`
and repeat with giant_boundary.py. Signed 1088-bit generation is finite.
The default build has smaller limits as documented in NATIVE.md.

## Dependent replay across the signed limit

GCC 14.2 passed the build, both corpora (348 runs, 174 replays) and
both edition 2 tasks again. In copies under build, changing the mirror
to `8 - i` printed `AAEAAAAACgEAAAAA`. Truncating the page count printed
`rows=1 pages=0 AAEAAAAACgEAAAAB` on generation and replay. The original
passed the same blob. Compile copies with `gcc -I. -O2 -std=c11 -ffp-contract=off build/pages-mut.c hegel.c -lm -lz -o build/pages-mut`
and substitute mirror-mut for the other task.

From properties run `python dependent_sign.py --worker c ../implementations/c/build/worker --out /tmp/sign.json`.
All 48 first-seed checks also passed a worker built with
`-U__BITINT_MAXWIDTH__ -O1 -fsanitize=address,undefined -fno-sanitize-recover=all`.
Wide dependent replay is internal to the worker. Public callbacks remain
limited to the selected signed width and the worker still refuses
dependent generation with a failure threshold.

### Dependent divisibility

GCC 14.2 passed the edition 2 commands above again, including the same
two mutations and repaired page replay. Both corpora passed with
348 runs and 174 replays. From properties run
`python dependent_modulus.py --worker c ../implementations/c/build/worker --out /tmp/modulus.json`.
A positive replay divisor may exceed the compiler width. The dependent
generator still refuses such filters and failure search.

### Wide list totals

GCC 14 passed make -B test build/worker build/verify and both corpora (348 runs and 174 replays). The mirror edit printed AAEAAAAACgEAAAAA and truncation failed at one row. AAEAAAAACgEAAAAB reproduced the second defect and passed after repair.

From properties run
`python list_total.py --worker c ../implementations/c/build/worker --out /tmp/total.json`.
The zero-sum shortcut relies on the 64-element cap. Failure windows still need to fit the compiled signed width.

## F513, F514, F533 and F534 tuple replay

GCC 14, json-c, zlib, IEEE binary32 and binary64 with round-to-nearest.
Run `make -B CC=gcc-14 test build/verify build/worker` then
`./build/verify ../../fixtures/fixtures.json ../../fixtures/extra.json`.
The corpus gave 348 generation runs and 174 final replays, zero skipped.
The fallback callback tests also passed. Both edition 2 examples passed.
Building temporary copies with `8 - i` and `rows / 10` gave exit 1 with
AAEAAAAACgEAAAAA and AAEAAAAACgEAAAAB respectively. The second recording
failed on the truncated formula and passed on the restored callback.

From properties run
`python check_float_product.py --worker c ../implementations/c/build/worker`.
All 832 replay checks matched. Running float_product.py,
float_product_search.py, mixed_order.py and tuple_ties.py with the same
worker and `--seed 1606437` then `--seed 1606581` and separate `--out`
files gave 416 matches per seed. The search uses the pinned generator
to supply tapes. C performs only replay. See NATIVE.md for limits.

In temporary worker builds, using signed generator order for tuple
comparisons lost 24 of 60 checks on seed 1606101. Removing binary32
projection lost 48. Converting integer draws to double before comparison
lost 22 of 108 on seed 1605101.

## F535 scalar and tuple replay

Repeat the edition 2 and corpus commands above. Both examples passed,
the two mutations produced the same blobs and the pages replay changed
from failure to pass. Corpus totals remained 348 generation runs,
174 replays and zero skipped. The floating extension is worker-only.

From properties, run `python check_c_floats.py` for 2,974 supplied
replays and the tiny-magnitude controls. The 240 generation requests
still error. `python check_float_product.py --worker c ../implementations/c/build/worker`
now includes the same 168 F535 checks in its 1,000 checks.
`python float_bounds.py --worker c ../implementations/c/build/worker --out /tmp/c-bounds.json`
matched 36 boundary pairs. These results overlap.

At seed 1607101, removing the pre-midpoint rounding branch in narrow_real
lost 47 of 84 checks. Including the midpoint in that branch lost three.
Run `python check_c_floats.py --seed 1607437 --out /tmp/first.json`
and repeat with 1607581 and a different output path. Both matched all
supplied replays (1,484 and 1,480 respectively). Builds use GCC 14
with -ffp-contract=off. Keep the default rounding mode.

## Float generation and public callbacks (F536)

Repeat the GCC 14 edition 2 commands above. Both examples passed, both
mutations exited 1 with the documented recordings and the saved row
passed after restoration. The fallback build and the extended integer
suite passed. The verifier matched 348 generation runs and 174 replays
with zero skips. The public callback regression in tests.c generates
the negative subnormal witness, changes its predicate, widens the draw,
then retargets the raw value. It also checks invalid widths, inexact
endpoints and negative zero. Public float failures currently retain
their first recording. See NATIVE.md for copy and shrink limits.

From properties run `python check_c_sampling.py`. The five campaigns
cover nine families with budgets 1–64. There were 2,268 executions on
2,267 distinct requests. The two batches each of F505–506, F519 and
F536 contribute 624 separate history checks. Generation and replay
overlap earlier controls. AddressSanitizer and UndefinedBehaviorSanitizer
also matched the primary batch of each history. At seed 1608101, using
the nearer endpoint as the simplest value lost 24 of 96 checks.
Recording projected bits before replay lost 60. The older
`python check_c_floats.py` still reports 240 errors on generation
requests with failure windows.

## Scalar float reduction (F537–538)

GCC 14. Repeated both edition 2 tasks and mutations as above, including
changed-predicate replay on the pages recording. Both examples passed.
Both mistakes exited 1 with the documented blobs. Default, fallback,
extended and sanitized callback tests passed. The corpus verifier matched
348 generation runs and 174 replays with zero skipped.

Run `python check_c_floats.py` and
`python check_subnormal_shrink.py --worker c ../implementations/c/build/worker`
from properties. The 240 earlier generation errors on bounded failure
windows now match. The same 2,974 supplied replays still match.
Five float_windows.py campaigns at seeds 1586501, 1586699, 1586981,
1609437 and 1609581 matched 128, 128, 1024, 256 and 256 requests,
respectively. Four inputs repeat. See NATIVE.md for scope.
