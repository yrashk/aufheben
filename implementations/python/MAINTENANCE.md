# Maintenance

## Install in a virtual environment

**Native adaptation.** This frontend retains upstream code and runs on a local engine.
The native package runs without Hegel’s Rust core. [Source history and tests](NATIVE.md)

This experimental package provides the `hegel` import using Python 3.11+
and the standard library. Install it in its own environment because the
upstream package also owns the `hegel` import.

```sh
python3 -m venv /tmp/aufheben-python
/tmp/aufheben-python/bin/python -m pip install .
```

## Evidence

From this directory, run the native corpus verifier and self-hosted
properties without site packages. The selected upstream tests need pytest.

```sh
python3 -S -m unittest -q test_engine test_frontend
/tmp/aufheben-python/bin/python -m pip install pytest
/tmp/aufheben-python/bin/python -m pytest -q tests/test_labels.py \
    tests/test_generators_numeric.py tests/test_generators_collections.py \
    tests/test_generators_combinators.py tests/test_generators_composite.py
```

Tested on CPython 3.12.14. The worker and native verifier matched 739
frozen runs. The verifier replays 198 failure blobs. The local tests
include a false property that shrinks to 10, replay against a changed
predicate, and seed sweeps for scalar float and unique set shrinking.
The five upstream files passed 96 tests on the latest run. They use random
seeds. Earlier runs exposed intermittent failures. Run them repeatedly.

From the [oracle environment](../../properties/README.md), in `properties/`:

```sh
python -S conformance.py --worker python -S ../implementations/python/worker.py
python differential.py --replay-all reports/python-37.json --worker python -S ../implementations/python/worker.py
```

The [first campaign](../../properties/reports/python-first.json) matched
875 generated inputs. Historical replay also matched all 3,224 inputs
from the six original campaigns and all 100 divisibility inputs.

## Scope and origin

The portable program interpreter and public frontend share the Python
case stream, primitive samplers, mutation and replay code. The worker
interprets the portable program directly. Its trace results do not imply
full public API compatibility. The frontend has a separate callback
scheduler. It supports basic properties, generation observations, integer
shrinking and mixed primitive replay. Its fallback shrinkers for compound and
floating-point values have no exact trace guarantee. Unsupported settings
may currently be ignored. Full reporting, profile and database semantics,
targeting, multiple failures, arbitrary-size distributions, advanced Unicode
filters, grammars, recursion, temporal and stateful operations still require
implementation or verification. The full upstream suite has not passed.

The MIT-licensed [Python frontend](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python)
and its top-level tests are preserved here, excluding the separate Hypothesis
port. See LICENSE. The upstream bridge contract is recorded in
`upstream-native.pyi`. This package replaces PyO3 with `hegel/_native.py`
and adapts the frontend runner and package metadata. Engine algorithms
derive from Aufheben's Racket port and Hegel, see LICENSE.hegel.

## Public frontend comparison

The second adapter executes the shared property callbacks through
`hegel.run`, `tc.draw` and `hegel.observe`. It imports the local frontend
and the portable property descriptions with site packages disabled.
From `properties/` run

```sh
python -S conformance.py --worker python -S ../implementations/python/frontend_worker.py
python differential.py --replay-all reports/python-37.json --worker python -S ../implementations/python/frontend_worker.py
```

The initial frontend check diverged on all 196 failures. Reporting shrink
acceptance after each decision and scheduling list shrink attempts through
the same callbacks brought all 684 frozen and 1,184 generated traces into
agreement. These comparisons include final blobs and partial choice nodes.
They do not check timing, span metadata, or every field of a shrink report.

## Recursive generation

The [tree campaign](../../properties/reports/trees.json) adds 300 inputs
and six frozen runs. Both Python adapters matched the generated traces.
Run the previous upstream pytest command with
`tests/test_generators_recursive.py` added. The six files passed 108 tests
in the latest run. The local suite now has nine tests and 690 frozen runs.
The public API supports dynamic branch arities, retry budgets and depth
limits. Only the binary-tree family has differential evidence for recursion.

### Filtered characters

The native frontend supports `g.characters` and `g.text` with ASCII,
Latin-1 or UTF-8, code point bounds, inclusions and exclusions. Intervals
exclude surrogate code points. Named category selection remains open.
See [F35](https://yrashk.com/aufheben/findings.html#F35).

## Mixed primitive failure replay

Both Python workers accept the [tuple replay operation](../../properties/README.md#mixed-primitive-replay).
The public adapter calls `hegel.run(..., reproduce_blob=...)` and reads the
local handle's recorded choices to expose a final event. The direct adapter
uses the portable interpreter. Both use the standard-library codec for
raw and compressed integer, Boolean, binary64, byte and Unicode scalar
choices. Raw float bits distinguish NaN payloads and the two zeros.
The 19 native tests include changed predicates, incompatible primitive
tapes, minimized Rust tuples and replay from a local failure observation.
Exact mixed shrinking and stochastic replay remain open.

## Cloned test cases

The native handle now supports `tc.clone()` and nested children. Tests cover
independent integer and Boolean draws, parent mutations, threaded draws,
generation-only confirmations and explicit replay. The native verifier
also runs nine [generation cases](../../properties/fixtures/clone-streams.json)
and fifteen [shrink cases](../../properties/fixtures/clone-shrink.json).
Run `python -S -m unittest -q test_engine test_frontend` in this directory.

A replay can stop after creating children without drawing any values.
The sum is then zero and each consumed child record is empty.
Both Python workers matched all 42 [prefix checks](../../properties/clone_prefix.py).
For an explicit changed threshold the workers return the completed passing
callback and consumed tape. Removing the threshold still rejects replay.

Shrinking supports a chain ending in one bounded integer and two root
siblings created before drawing one bounded integer each, in either order.
A chain can also end in two draws with identical integer bounds,
including ranges that exclude zero. The two maxima can differ when
both lower bounds are zero. Two siblings can use independent signed
bounds. Longer child sequences, worker attribution, general child span
labeling and nondeterministic replay remain open. The short DEFLATE encoder follows
miniz_oxide 0.8.9 for single blocks through 8,192 bytes. Longer tapes use zlib. See [LICENSE.miniz](LICENSE.miniz).

## Shrinking with required list elements

Each Python path matched 88 generated programs and two reductions for
lists with minima of three through five. Both also matched 90 independent
replays and 90 changed predicates each. From `properties/`, generate the
fresh cases and repeat the comparison with the pinned oracle.

```sh
python list_minima.py --worker "python -S ../implementations/python/worker.py" \
  --seed 1451873 --cases 64 --out /tmp/python-minima.json
python recheck.py reports/list-minima-before.json /tmp/python-minima.json \
  --worker "python -S ../implementations/python/worker.py" \
  --worker "python -S ../implementations/python/frontend_worker.py" --replay --check-fixed
```

For the two saved regressions the callback interrupts three times in a
row on the prefix `[True, 0, True, 2, True]`. Each attempt asks for a
third element after the candidate tape has run out. A check limited to
the final minimum would miss these interruptions.

### Shrinking after a deletion

On CPython 3.12.14 the direct and frontend workers each matched 880
histories, 612 independent replays and 612 changed predicates. Both
also matched 65 inputs requiring optional elements, with another 12
replays and 12 predicate changes per path. All 43 local tests passed.
From `properties/`, use Bash and the [sum inputs and fresh 40 programs](../../properties/README.md#list-order-checks-after-the-scheduler-change).

```bash
paths=(--worker "python -S ../implementations/python/worker.py" --worker "python -S ../implementations/python/frontend_worker.py")
python recheck.py reports/{list-multiple-high-before,list-minima-before,ruby-list-minima-before,list-minima-multiple,nim-redistribution-before,pair-limit,pair-cache,fixed-pair-wide}.json /tmp/sf187.json /tmp/after190.json --replay --check-fixed "${paths[@]}"
python recheck.py reports/{list-minima-extra,list-extra-boundary}.json --replay --check-fixed "${paths[@]}"
```

### Non-scalar text in replay suffixes

A V1 text field contains a count followed by that many little-endian
32-bit words. The decoder preserves a complete field with a surrogate
or an out-of-range value as opaque data. A callback can stop before
that field, but cannot consume it as Unicode text. A missing word still
invalidates the whole tape. At seed 1452225 the scalar replay matrix
matched all 1,296 probes, including 484 changed predicates.

## Swap items between two baskets

The first failure comes from quantities `(11, 5)`. Follow the first four
shrink attempts in the [recorded comparison](../../properties/unequal_pairs.py).

### Replay notes and multiple failures

CPython 3.12.14 passed 61 standalone tests with
`python -S -m unittest -q test_engine test_frontend`. In a separate native
environment with pytest, `python -m pytest -q tests/test_runner.py::test_reproduce_failure_replays_blob`
passed. The [public replay law](../../properties/README.md#stacked-python-replay)
checks ordered exceptions across supplied blobs. Generation still calls the
reproducer. Discovery of multiple origins in a single search remains open.

Both edition 2 manual snippets passed under `python -S` with this directory
on PYTHONPATH. Strict endpoints failed on (0, 0, 0). Adding one dollar
failed at zero cents. Replaying AAEAAAAACgEAAAAA repeated that assertion
without another decorator hint. Repairing the price returned DidNotReproduce.

The offline conformance command above matched 739 frozen runs. From
`properties/` the following fresh campaign matched all 108 requests on
each path. These search and replay checks use the same histories as the
fresh public API batch and do not add to its score.

```sh
python filtered_history.py --seed 1474199 \
  --worker python 'python -S ../implementations/python/worker.py' \
  --worker python-frontend 'python -S ../implementations/python/frontend_worker.py' \
  --out ../.venv/recheck.json
```

### First replay mismatch

On CPython 3.12.14 the standalone command passed 63 tests. Both
`worker.py` and `frontend_worker.py` matched 739 frozen runs apiece via
the offline conformance command above. Rechecked the edition 2 snippets
with `python -S` and this package on PYTHONPATH. Strict endpoints failed
at (0, 0, 0). Adding a dollar failed at zero cents, replay reproduced it
and the repaired prices raised DidNotReproduce on that recording.

See [public replay diagnostics](../../properties/README.md#python-replay-divergence)
for commands and retained inputs. On seed 1475001, changing the first
mismatch to the last broke 36 comparisons. Using parent choice positions
as stream ordinals broke 60. Reducing four attempts to three broke 109.
These are overlapping negative controls run on separate copies of the
native package. The diagnostic comparisons cover sequential V1 replay.
They do not verify concurrent output, an output callback that raises,
forced choices or nondeterministic graphs.

## Dependent integers

On CPython 3.12.14 the two test modules above passed 64 tests with -S.
Both manual snippets passed. Strict picker comparisons failed at zero
and adding a dollar failed at zero cents. Replaying AAEAAAAACgEAAAAA
failed again and raised DidNotReproduce after repair. The engine now
tests the third value. Both workers replay the three recorded choices
and evaluate a changed predicate. These checks leave dependent shrink
schedules open. See the [law](../../properties/README.md#dependent-interval-histories).

## Signed singleton lists

The program engine used to insert continuation choices during singleton
shrinking. It now preserves the scalar tape and wraps the callback value.
The public frontend already matched these cases. Longer signed lists
still need general shrink comparisons.

CPython 3.12.14 passed 65 tests with
`python -S -m unittest -q test_engine test_frontend`. Both edition 2
snippets passed. Strict picker comparisons failed on three zeroes and
adding a dollar failed at zero cents. Replaying AAEAAAAACgEAAAAA failed
again before repair and raised DidNotReproduce afterward.

## Signed pair histories

The direct and adapted paths share the tuple search in hegel/shrink.py.
For fixed pairs with equal bounds spanning zero, check interrupted
deletions, sign changes, redistribution and zero probes after either
coordinate changes. Variable lengths remain outside this evidence.

Python 3.12 passed 67 tests. The strict picker failed at (0, 0).
The dollar mutation failed at zero cents. AAEAAAAACgEAAAAA reproduced
that failure and raised DidNotReproduce after repair.
Both edition 2 manual tasks passed before mutation.

## Signed pair pass order

Both edition 2 examples passed before mutation.
CPython 3.12.14 passed 68 native tests with site packages disabled
and 96 selected upstream pytest tests in an isolated environment.
The strict picker failed at (0, 0), and the price mutation failed at
zero cents. Replaying AAEAAAAACgEAAAAA after repair no longer reproduced.
The direct and public workers share the same pair reducer.

The worker can expose a rejected callback on explicit replay with
`observe_rejection: true`. Ordinary failure replay still treats a
rejection as nonreproduction. The [pass-order law](../../properties/signed_pair_passes.py)
covers fixed homogeneous signed pairs. Nested pairs and changes in the
number of draws during an inspection remain outside this evidence.

## Forced product replay

CPython 3.12.14 passed both edition 2 examples. Strict inequalities
failed on the zero interval. Adding a dollar failed at zero cents and
reproduced with AAEAAAAACgEAAAAA. Removing the extra dollar gave
DidNotReproduce. The native command above passed 70 tests. Both worker
paths matched all 80 requests in forced_product.py at seed 1497001.
Forced Booleans replace their replay positions. A later ordinary choice
must still exist. The tests do not establish arbitrary graph replay.

## Binary32 overflow and replay

CPython 3.12.14, manual edition 2. Ran both README snippets from this
directory using Python with `-S` and the exact blocks passed via `-c`.
Both passed 100 cases. Strict picker bounds failed at (0, 0, 0).
Adding a dollar failed at zero cents. Recording AAEAAAAACgEAAAAA
failed again before repair and raised DidNotReproduce after repair.
The three new float tests failed on the earlier engine. Removing the
clamp, changing its endpoint order, omitting subnormal rerouting or
disabling clipping each triggered a test when applied in memory.

Run `python -S -m unittest -q test_engine test_frontend` here (73 tests).
The five selected upstream files above passed 96 tests. Reproduce the
[worker campaigns](../../properties/README.md#python-float-repair-and-retained-evidence)
from the properties directory. The [prior results](../../properties/reports/python-float-before/)
retain the public and direct failures. The frontend and worker share
the float implementation. Pinned replay can still return a subnormal
when disabled after cancellation at a negative ceiling (F491). Matching
this observable behavior leaves the upstream semantic issue open.

## Scalar float reduction and widened replay

CPython 3.12.14, edition 2. Both README blocks passed 100 cases under
`python -S`. Strict picker bounds failed at (0, 0, 0). Adding a dollar
failed at zero cents. Tape AAEAAAAACgEAAAAA reproduced the mistake and
raised DidNotReproduce after repair. The two workers share this API.

Run `python -S -m unittest -q test_engine test_frontend` (76 tests).
The five selected upstream files plus tests/test_generators_recursive.py
passed 108 tests under pytest 9.2.0. [Window and midpoint campaigns](../../properties/README.md#python-scalar-float-reruns)
check the direct engine and adapted API independently. Both now evaluate
float replay predicates. Without a threshold, failure replay still checks
that the draw completed.

In-memory mutations skipped the first rounding precision, saved the upper
endpoint and bypassed rank bisection. The first two broke the fraction
and midpoint tests. The third survived the midpoint example. Reducing
seed 1 from budget 9 to 3 on [−20/256,−1/256] with failure window
[−9/256,−6/256] preserved the final −1/32 but cut 46 attempts to four.
The rank regression catches that omission. At that revision the direct
reducer declined large and nonfinite starting values. See F521 below.

## Float tuple replay

CPython 3.12.14. Both edition 2 examples passed. The strict picker failed at (0, 0, 0). Adding a dollar failed at zero cents. Tape AAEAAAAACgEAAAAA reproduced before repair and raised DidNotReproduce after repair.
Run `python -S -m unittest -q test_engine test_frontend` here. 76 tests passed.

[Tuple comparisons](../../properties/README.md#float-tuple-replay-repairs) cover 496 replays per tested path.
The adapted worker now constructs nested product generators recursively. Both workers share the Python engine. These checks do not establish general mixed tuple
generation or shrink parity.

## Scalar and singleton float replay

CPython 3.12.14. Both edition 2 tasks passed. The strict picker failed at (0, 0, 0). Adding a dollar failed at zero cents. Tape AAEAAAAACgEAAAAA reproduced before repair and raised DidNotReproduce after repair.
Run `python -S -m unittest -q test_engine test_frontend` here. 76 local tests and 108 selected upstream tests passed.

[Replay checks](../../properties/README.md#scalar-and-singleton-repairs) cover 622 earlier outcomes and 336 new
steps per path. The direct engine checks endpoint precision before stepping an open bound. The adapted frontend already rejected these arguments.
The wire protocol does not distinguish exception types on rejected
requests. Exact shrinking at the largest finite value remains open.

## Float span copies

The worker caches raw float tapes. The adapted runner now proposes copies after successful float cases and the frontend worker compiles nested products recursively.
[Both seeds](../../properties/README.md#raw-float-span-copies) matched all 216 steps per path. The probes cover generation and replay only.
The local suites passed 76 tests and the five selected upstream files passed 96. Both manual programs passed and their prescribed changes failed. Run the corresponding worker from properties with check_float_verdict.py as shown in the linked instructions.

## F521 infinity and large magnitudes

CPython 3.12.14. Both edition 2 README tasks passed under `python -S`.
Strict picker endpoints failed at (0,0,0). Adding a dollar failed at zero
cents. AAEAAAAACgEAAAAA reproduced the defect and missed after repair.
The adapted API and direct worker share the scalar reducer.
`python -S -m unittest -q test_engine test_frontend` passed 79 tests.
The six upstream files above passed 108 tests in the separate pytest
environment. Each worker matched 739 frozen runs. Run the
[three cohorts and boundary sweep](../../properties/README.md#python-infinity-reruns)
from properties. Negative infinity, NaN canonicalization, forced values
and mixed-choice reduction remain unverified.

At seed 25, budget 1, binary64, fail at or above 1.25 × 2⁸⁰.
Removing the 64-bit growth limit took 247 calls instead of 244.
At exponent 128 omitting numerator truncation took 144 instead of 197.
Skipping the maximum index removed the negative NaN probe when a
binary32 search retained infinity. All three in-memory mutations failed
the engine regressions. See pinned native/shrinker/search.rs 95–110,
floats.rs 23–48 and 176–239, index_passes.rs 218–249 and
native/core/choices.rs 799–913.

## F522 negative infinity and predicate transforms

CPython 3.12.14, manual edition 2. Both README tasks passed under
`python -S`. The strict picker failed at (0,0,0). Adding a dollar failed
at zero cents. AAEAAAAACgEAAAAA reproduced the defect and missed after
repair. Both paths share the direct verdict for replay. The adapted
frontend uses the shared recorder during search. The public regression
in test_frontend.py uses the local runner with an ordinary callback.

Run `python -S -m unittest -q test_engine test_frontend` (81 tests)
and the six upstream files above (108 tests). Each worker matched 739
frozen runs and 496 float product checks. [Reruns](../../properties/README.md#python-negative-infinity-reruns)
cover both widths. An in-memory mutation retaining the original sign
after accepting positive infinity failed test_float_sign_window on
callback 10. It supplied negative binary64 maximum despite projecting to
the same positive public draw. Initially failing NaNs, forced choices
and mixed-choice shrinking remain open.

## F523 tied NaN replacement

CPython 3.12.14. Both edition 2 README examples passed under `python -S`.
Strict picker bounds failed on (0,0,0) and the extra dollar failed at
zero cents. AAEAAAAACgEAAAAA reproduced the latter and missed after repair.
Run `python -S -m unittest -q test_engine test_frontend` (83 tests).
The six upstream files passed 108 tests. Both paths matched 739 frozen
runs, 496 float product checks and the [NaN cohorts](../../properties/README.md#python-nan-tie-reruns).

The reducer separates sort order from mutation rank following pinned
native/core/choices.rs 788–796 and 837–913. For a single failing NaN
the canonical probe can change the tape without an improvement
(native/shrinker/floats.rs 122–159). Two in-memory mutations failed
test_nan_tie. Skipping tied replacement kept AAEAAAACFpFhVODo9/8= at
seed 324 instead of AAEAAAACAAAAAAAA+H8=. Counting the tie as accepted
failed the decision assertion. A changed predicate that shortens the
consumed suffix, forced choices and mixed-choice reduction remain open.

### F524 conditional suffixes

Edition 2 tasks rerun on Python 3.12.14. Strict picker bounds failed on
(0,0,0). Adding a dollar failed at zero cents. AAEAAAAACgEAAAAA replayed
the failure and raised DidNotReproduce after repair. Run
`python -S -m unittest -q test_engine test_frontend` (85 tests).
The six upstream files passed 108 tests. Each worker matched 739 frozen
runs, 496 float product checks and [three F524 cohorts](../../properties/README.md#python-conditional-suffix-reruns).

The shared implementation follows pinned native/shrinker/floats.rs
134–154, index_passes.rs 45–178 and 218–300, mutation.rs 64–104,
scheduling.rs 92–175 and the prefix cache in test_runner.rs 3338–3375.
At seed 84 two in-memory mutations failed test_float_prefix_shrink.
Dropping the tied replacement kept AAIAAAACT5rBi0my/X8BAA== on the
fixed schedule. Reducing the retry count to five produced 68 callbacks
instead of 78 on the shortened schedule. test_nan_suffix_recording
checks public replay at probability one and its immediate predecessor.
Only unforced NaN heads with Boolean tails are covered during search.
Other tail types, forced search and rejection remain open.

A separate budget-two sweep used `list(float_suffix.probes(width, seed,
2, count, nested, True))` with affine_history.measure from properties/.
Cross widths 32 and 64 with seeds 84, 108, 287, 324, 368, 451, 636, 913,
counts 1 through 3 and both grouping modes. All 96 histories matched
every step on each path. These overlap the generated cases and do not
enter published scores.

The first F524 change also confirmed unrelated scalar failures when
shrinking was off. Pages caught six calls instead of one for the
unsupported target operation in F363. Limit the new confirmations to
the same NaN and Boolean tapes as reduction. Both editions of
`python public_history.py rounding` (seeds 1533101 and 1533259) again
match the saved reports byte for byte. Scalar target search remains
unsupported. Reran both edition 2 tasks and mistakes with the same
witnesses, all 85 local and 108 upstream checks, the adapted float
product checks and all three F524 cohorts after narrowing dispatch.

### F525 target reservations

Python 3.12.14. Repeated both edition 2 tasks. Strict picker bounds
failed at (0,0,0) and the extra dollar failed at zero cents. The price
blob AAEAAAAACgEAAAAA reproduced and raised DidNotReproduce after repair.
Run `python -S -m unittest -q test_engine test_frontend` (86 tests).
The same six upstream files passed 108 tests. The
[three batches](../../properties/README.md#target-reservations-f525)
compare isolated hegeltest 0.6.1 with the standard-library-only adaptation.

The per-attempt registry follows d5c3c738 native/data_source.rs
557–574. The public regression test_replay_target_scope also passed
against the original. Giving clones separate registries missed a
duplicate. Checking collisions before finiteness returned the wrong
diagnostic. Both in-memory mutations failed that regression.
Generation still lacks target support. Exact diagnostic formatting
for all Unicode versions and float decimal ties remains unverified.

From properties/, `python -m unittest test_public_history` passed
114 tests. The frontend matched 739 frozen runs. Additional
`python public_history.py reservations --seed N` checks at 1597401,
1597579, 1597721 and 1597835 matched all 48 steps per seed. These
overlap the stored reports and do not enter the score.

### F526 target search and event precedence

Python 3.12.14. Ran both edition 2 programs and their mistakes.
Strict picker bounds failed at (0,0,0). Adding one dollar failed at
zero cents. AAEAAAAACgEAAAAA reproduced the defect and produced
DidNotReproduce after repair. From this directory run
`python -S -m unittest -q test_engine test_frontend` (89 tests) and
`python -m pytest -q tests/test_labels.py tests/test_generators_{numeric,collections,combinators,composite,recursive}.py tests/test_test_case.py::test_target_event_and_event_value tests/test_explicit_and_errors.py::test_explicit_target_and_events_are_ignored`
in the development environment (110 upstream tests).

The optimizer adapts MIT-licensed d5c3c738 libhegel/src/native/targeting.rs
62–79, 154–231 and 243–493. See LICENSE.hegel. In _native.py, events
and targets share a callback lifetime but use separate maps, following
data_source.rs 557–590 and test_runner.rs 3155–3157 and 3284–3314.
[Results and saved failures](../../properties/README.md#python-target-search-reruns)
include the generation paths that were open in F525.

Three in-memory mutations failed public regressions. At seed zero,
budget 13, targeting the displayed event selected 64 instead of 220065.
Starting after nine valid cases changed the phase boundary. At budget
14, restarting a reverse scan after extending slot zero skipped the
second (220066, 5) and reached (220066, 6) early. Both callbacks were
also checked on the original Python package. With the Boolean plateau,
both paths emitted the same three target observations at budget 18.
The five saved discovery seeds now compare both paths in
`python -m unittest test_public_history.Histories.test_discovery_seeds`
from properties/. Full statistics, nondeterministic optimization,
simultaneous failures and arbitrary shrink/target interactions remain
outside this evidence. Event ordering under thread contention is untested.

From properties/, `python -m unittest test_public_history` passed 117
tests. Both Python workers matched all 739 frozen runs. The direct
worker checks portable tapes and does not expose this public optimizer.

### Pool restoration and rule scheduling (F527)

With CPython 3.12.14, run the two edition 2 README programs with
`python -S`. Both passed. Strict bounds failed at (0, 0, 0). Adding a
dollar failed at zero cents, reproduced from `AAEAAAAACgEAAAAA` and
raised DidNotReproduce after restoring floor division.

Run `python -S -m unittest test_engine test_frontend` and, with the local
test dependencies, `python -m pytest -q tests/test_stateful.py`. All 42
retained stateful tests passed. The race depends on thread timing.
The pool regression also passed on isolated hegeltest 0.6.1 with
libhegel 0.53.8. Removing reinsertion from Pool.restore failed it.
At seed zero the interrupted filter leaves three distinct empty lists
and tail 7. Accepting the last borrow on the same recording leaves two
and tail 2. Repair gives four misses.

See [paired histories](../../properties/README.md#python-pool-and-machine-repair).
Run `python history_surface.py` and `python -m unittest test_public_history`
from properties with the pinned original installed. Both Python workers
matched 739 frozen runs separately. Round removal is a bounded fallback.
General shrink traces, graph recordings, confirmation under changing
predicates, observation files and exact worker timing remain open.

### Strict final observations (F528)

CPython 3.12.14 passed both edition 2 examples under `python -S`.
Strict picker bounds failed at (0, 0, 0). An extra dollar failed at
zero cents and reproduced from `AAEAAAAACgEAAAAA`. Restoring floor
division gave DidNotReproduce on that recording.

Run `python -S -m unittest test_engine test_frontend` (91 passed) and
`python -m pytest -q tests/test_stateful.py` (42 passed). The new
test_final_observation_delivery also passed on isolated hegeltest 0.6.1
with libhegel 0.53.8. Delivering before checking the origin leaked a
sixth event on rejection. Copying the generation listeners dropped the
stable final event when the generation phase was hidden. Both mutations
failed the regression. Replay after rejection completed four attempts.

[Paired evidence](../../properties/README.md#strict-final-observations-f528)
covers strict generation with shrinking disabled. Statistics, quiet
confirmation, graph replay and general listener changes remain incomplete.

### Child span closure (F99)

Both edition 2 examples passed on CPython 3.12.14 with `python -S`.
Strict bounds failed at (0, 0, 0). Adding a dollar failed at zero cents,
reproduced from `AAEAAAAACgEAAAAA` and gave DidNotReproduce after repair.
Run `python -S -m unittest test_engine test_frontend` (92 passed) and
`python -m pytest -q tests/test_stateful.py` (42 passed). Both workers
matched 739 frozen runs. The new regression also passed on isolated
hegeltest 0.6.1 with libhegel 0.53.8.

[Campaigns and commands](../../properties/README.md#closing-interrupted-child-spans-f99)
cover interrupted integer draws at depths one through four. Replaying
the recorded zero against a threshold of one gave four misses at each
depth. General clone scheduling and mixed shrinking remain incomplete.

### Summary delivery and listener changes (F529)

CPython 3.12.14 passed both edition 2 README programs with `python -S`.
Strict picker bounds failed at (0, 0, 0). An extra dollar failed at
zero cents and reproduced from `AAEAAAAACgEAAAAA`. Restoring floor
division gave DidNotReproduce on the same recording.

Run `python -S -m unittest test_engine test_frontend` (93 tests) and
`python -m pytest -q tests/test_stateful.py tests/test_runner.py::test_an_output_sink_raising_is_reported_as_unraisable tests/test_test_case.py::test_target_event_and_event_value`
(42 stateful tests and two output checks). The new observer regression
also passed on isolated hegeltest 0.6.1 with libhegel 0.53.8. Propagating
the listener error or skipping generation accounting failed the test.
Replaying the saved 7 under the repaired predicate gave four misses.
Both Python workers matched 739 frozen runs independently.

[Paired evidence](../../properties/README.md#listener-handoff-f529)
excludes runtime lines. Native durations measure the callback, without a
separate data-generation estimate. The default error hook prints the
traceback directly. Custom hooks receive the exception fields on a
SimpleNamespace. Exact default diagnostics, simultaneous listener
changes, file output, detailed shrink metadata, nondeterministic
measurements and statistics on specialized fallback reducers remain open.

### Observation append order and retry (F530)

CPython 3.12.14 passed both edition 2 examples under `python -S`.
Strict picker bounds failed at (0, 0, 0). An extra dollar failed at zero
cents, reproduced from `AAEAAAAACgEAAAAA` and gave DidNotReproduce after
restoring floor division.

Run `python -S -m unittest test_engine test_frontend` (94 tests) and
`python -m pytest -q tests/test_stateful.py` (42 tests). The recovery
test deliberately emits one append warning. It also passed on isolated
hegeltest 0.6.1 with libhegel 0.53.8. It reproduces a blocked path, repairs
the destination during the final callback, retries in a new run and
replays 7 after fixing the predicate. Keeping the writer enabled after
failure, skipping the failed scan or disabling stale-file removal each
failed the regression. Use only temporary directories for retention tests.

The retained settings suite reads `libhegel/include/hegel.h` relative to
its original source layout. The initial run could not find that file.
To repeat the 54 passing tests, copy tests/test_settings.py and
tests/conftest.py unchanged under a temporary frontends/python/tests,
place the [pinned header](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/include/hegel.h)
under libhegel/include there, then run `python -m pytest -q` with that
test file's absolute path from this API directory. Only the header is
used for the fields comparison. The tests run on the native Python package.

Both workers matched 739 frozen runs and 96 replays from the primary
child-span campaign. [Paired histories](../../properties/README.md#observation-append-order-f530)
showed 28/44 exact metadata steps before the scalar repair below. No evidence for durability
after a crash, racing writers or automatic profile selection is implied.

### F531–532 scalar shrink observations

Run `python -S -m unittest test_frontend.NativeProperties.test_scalar_shrink_steps`
from this directory. Seed 30 caches the negative recording before the
sign swap. The visible increment probe starts at candidate 2. Seed 0
shows both probes. The same test passed against Python 0.6.1 with the
oracle encoder. In-memory mutations that omitted cached attempts, started
candidates one too high or reported probes as full attempts each failed.
See the [six report pairs and commands](../../properties/README.md#scalar-shrink-metadata-repair).
Pass details remain limited to deterministic scalar integer paths.
Multiple origins, variable draw shapes and general nested scheduling
remain open.

Edition 2 picker and prices passed with `python -S`. Strict bounds failed
at (0, 0, 0). Adding one dollar failed at zero cents. Replaying
`AAEAAAAACgEAAAAA` reproduced the defect and raised DidNotReproduce
after repair. The local engine and frontend suites passed 95 tests and
the retained stateful suite passed 42.

Both Python workers matched the 739 frozen cases and all 1,184
replays of python-37.json with the commands above.

## Scalar improvement limit (F538)

Python 3.12.14. The two README programs passed under python3 -S.
Strict inequalities failed at zero and the extra dollar failed on
AAEAAAAACgEAAAAA. Replaying it failed again and the restored predicate
raised DidNotReproduce. The engine and frontend suites passed 95 tests.
Run `python check_subnormal_shrink.py --worker python 'python -S ../implementations/python/worker.py' --worker python-frontend 'python -S ../implementations/python/frontend_worker.py'`
from properties. Both paths share the scalar reducer. They stop after
500 accepted changes in 2,689 attempts. This checks the improvement
limit separately from elapsed time, stalling and multi-choice reduction.
