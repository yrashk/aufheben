# Python implementation notes


**Native adaptation.** This frontend retains code from [hegeldev/hegel at `d5c3c738`](https://github.com/hegeldev/hegel/tree/d5c3c7388768de8c039a46bc09edb44344ec438f/frontends/python) and uses a native engine.

This port replaces the PyO3 extension with a Python module implementing the same bridge contract. The frontend runner and exports changed. The direct portable worker bypasses that runner, so the frontend worker is tested separately.

**Source evidence.** `upstream-native.pyi` matches the original stub. Compare `hegel/runner.py` and `hegel/__init__.py`. The top-level test files are retained, excluding the separate Hypothesis port. See the [license](LICENSE) and [engine notice](LICENSE.hegel).

**Native entry point.** [`hegel/_native.py`](hegel/_native.py) · [first local revision of this file](https://github.com/yrashk/aufheben/commit/43c997cfc5e7941187ce9963f592a5bd6ab3a35e).

**Upstream comparison.** We tested the unmodified binding separately. [Upstream test results](../../baselines/reports/python.json).

**Scope.** Some settings are ignored. Database, targeting, stateful behavior and general shrinking remain incomplete.

## Inspect the implementation

See [the maintenance notes](MAINTENANCE.md) for build commands, tests and current limits.
The [inventory](../PORTS.md) records upstream dependencies and attribution.

From the repository root, compare tracked source files to the pinned
archive with `python3 implementations/provenance.py python --diff`.
The [comparison guide](../PORTS.md#comparing-source-files) explains which
paths are mapped and how to interpret the output.

## Required list elements

The public frontend and portable worker both use [the local reducer](hegel/shrink.py).
Variable integer lists starting at zero now use the same deletion pass
for every minimum length. It compares consecutive windows of one through
four typed choices, verifies their constraints and forced flags, and tries
later cuts first. This follows `delete_between_repeats` in libhegel 0.53.8.
The local frontend sends each proposal through the property callback.
See the [direct engine tests](test_engine.py) and [public API tests](test_frontend.py).

List passes use the stable priority rule in
`libhegel/src/native/shrinker/scheduling.rs` (0.53.8). Each sweep promotes
passes that shortened the tape, followed by passes that changed values.
Ties preserve the preceding sweep's order. Integer transfers and joint
lowering are separate passes. Both Python paths run this scheduler
locally. The tests cover bounded list sums and the order of proposals
after an accepted deletion. They do not cover arbitrary pass combinations.

### Recursive replay

A recorded retry can discard a completed tree. Replay consumes the retry
flag even without a random source and retains the discarded choices in
the trace. The regression tape first yields `-2`, then returns `[3, 0]`
after all 11 choices. See the [replay checks](../../properties/README.md#recursive-failure-replay).

The [address replay check](../../properties/address_replay.py) uses
an unconditional failure after one IP address or UUID draw. The worker
returns the consumed choices, including bits overwritten by UUID
versioning. It rejects a missing final field. This check does not
exercise address shrinking.

## Boolean copy proposals

The worker's program compiler previously gave fair and weighted Booleans
different span labels. The public Python frontend already maps both
constructors to the same `Booleans` class. Grouping first and checking
probability constraints after selecting a pair restores the same proposal
order in the program engine.

With seed 0 and budget 11, draw a tuple of a fair Boolean, a probability-zero
Boolean and another fair Boolean. Callback 11 originally produced
`[true, false, false]`. The pinned oracle and the corrected engine produce
`[false, false, false]`. The middle choice remains forced in both cases.
[Native tests](test_engine.py) also cover probabilities 0.125 and 0.5.

## Which pairs use the integer shrinker?

The frontend records the labels of the two fields inside a single draw.
For two integers with identical constraints or a shared lower bound of zero, the reducer can swap matching
fields early and try a later numeric swap even when the labels differ.
It tests raw values and lets the callback project them again on each
attempt. The [worker comparison](../../properties/pair_shrink.py) checks
the direct engine and the public frontend separately. They share the
[reducer](hegel/shrink.py). Wider tuples and arbitrary generators still
need separate coverage.

## When basket sizes differ

The pair reducer also handles two integer domains that both start at zero
and have different upper bounds. A swap between matching generator labels
can replace an incompatible value with the next legal choice after zero.
A numeric swap requires both values to fit. Replay checks both bounds
against the saved quantities. See the [five replay variations](../../properties/unequal_pairs.py).

Both Python workers support `counted-sum` during replay. The local
engine sums the consumed suffix. The public frontend uses sequential
integer draws and the shared property callback. With `shrink: false` they also
generate packets. The public runner confirms failing integer tapes
four times before reporting the final case when shrinking is off.
With `shrink: true` and `fail_at: 0`, the counted reducer can reach an
empty packet. Complete probes use the sum, interrupted probes retain
their partial tape. A positive threshold of one
also works when the first failing packet starts with a positive reading.
This subset uses maxima through ten without filtering. After retaining
one reading, the reducer can lower it to one. A first reading of zero
and thresholds above one remain open.

The native replay loop retries each supplied V1 recording up to four
times. A reproduced exception retains its draw notes without invoking
the reproducer again. See [public replay evidence](../../properties/README.md#stacked-python-replay)
for the retry schedules and exception groups tested.

A supplied V1 recording now tracks the first incompatible position across
the parent and its clones. An unmatched clone still returns a handle, so
a user exception before the next draw can reproduce. See the [divergence
law](../../properties/README.md#python-replay-divergence) for sequential
stream coverage and limits.

## Signed pair histories

The direct and adapted paths share the tuple search in hegel/shrink.py.
For fixed pairs with equal bounds spanning zero, check interrupted
deletions, sign changes, redistribution and zero probes after either
coordinate changes. Variable lengths remain outside this evidence.

See the [pinned integer passes](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L357-L465)
and the [signed pair law](../../properties/signed_pair_history.py).

For signed lists of length two, a [successful sign change](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/integers.rs#L91-L101)
can immediately lower both distances. After bisection stabilizes, the
[individual inspection](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/deletion.rs#L161-L211)
records the trial one step closer to zero without adopting it.

The shared Boolean draw now marks forced replay slots for both weighted
Boolean generators and collection markers. The public frontend checks
for a missing ordinary slot before the call returns. The direct worker
checks the consumed tape after the callback. A shrink probe still has
a strict prefix budget. See [forced product replay](../../properties/forced_product.py).

The direct and adapted Python paths share the width conversion in
[`hegel/floats.py`](hegel/floats.py). Its overflow adjustment follows
the pinned [finite remapping rule](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L1323-L1338).
The frontend still resolves generator defaults. See the
[finite replay evidence and limitations](MAINTENANCE.md#binary32-overflow-and-replay).

The direct engine and adapted frontend share a native Python
[scalar float reducer](hegel/float_shrink.py). Its rank ordering and
candidate passes follow the [pinned float shrinker](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/floats.rs)
and the [Aufheben Lua reducer](../lua/float_shrink.lua). Neither is invoked
at runtime. The engine compares raw binary64 choices and calls the property
at its requested width. See [LICENSE.hegel](LICENSE.hegel) and the
[paired evidence](../../properties/README.md#python-scalar-float-reruns).
Both paths now reduce an unforced scalar through infinity and large
magnitudes, including the 64-bit search growth limit and the truncated
128-bit numerator. The [F521 reruns](../../properties/README.md#python-infinity-reruns)
exercise positive infinity. The [F522 reruns](../../properties/README.md#python-negative-infinity-reruns)
cover negative infinity and signed ceilings. The [F523 reruns](../../properties/README.md#python-nan-tie-reruns)
cover single-choice NaN payload ties and strict improvements to infinity.
Mixed draw histories still lack equivalent evidence.

The [float tuple replay checks](../../properties/README.md#float-tuple-replay-repairs) exercise numeric and Boolean
leaves, including reached and skipped NaNs. The adapted worker now constructs nested product generators recursively. Both workers share the Python engine.

[Scalar and singleton replay](../../properties/README.md#scalar-and-singleton-repairs) checks endpoint precision
and numeric windows at finite maxima. The direct engine checks endpoint precision before stepping an open bound. The adapted frontend already rejected these arguments.

## Float span copies

The worker caches raw float tapes. The adapted runner now proposes copies after successful float cases and the frontend worker compiles nested products recursively.
[Both seeds](../../properties/README.md#raw-float-span-copies) matched all 216 steps per path. The probes cover generation and replay only.

## Conditional Boolean suffixes

The direct and adapted runners share the NaN prefix reducer in
`hegel/float_shrink.py`. It compares consumed lengths before float order
and Boolean values. A strict probe can interrupt where an extending
probe draws a fresh tail. [F524](../../properties/README.md#python-conditional-suffix-reruns)
covers 169 distinct requests per path, including changed predicates,
tuple grouping, forced replay and stale recordings. Other suffix types,
forced search and rejection during reduction remain open.

## Target observations on replay

An explicit blob replay shares one target registry across its clone
family and resets it before each retry. Nonfinite scores fail before
duplicate detection. [F525](../../properties/README.md#target-reservations-f525)
matches all 12 subsets across three batches. Scored replay and rejection
also match in the score conversion and competing label histories.

## Target search and observations

The adapted Python runner uses [targeting.py](hegel/targeting.py).
It schedules deterministic climbs after warm-up, shares winners between
labels, and separates visible event values from the scores driving
proposals. This is a Python adaptation of
[the pinned optimizer](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/targeting.rs)
under the [MIT notice](LICENSE.hegel). It reuses the native Python
integer search and typed tape decoder. No Rust engine runs in this path.

[Two batches](../../properties/README.md#python-target-search-reruns)
cover 854 distinct requests across nine laws. They exercise rejection,
large integers, float precision, byte widths, changing schedules and
interleaved budgets. Nondeterministic races, statistics, multiple
simultaneous failure origins and exhaustive combinations of growth,
rejection and shrink phases remain open. The direct worker has no
public target callback.

### Stateful Python frontend

[Pool and machine choices](hegel/state_engine.py) implement the pinned
[ID allocation and pool selection](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state.rs#L3095-L3196)
and [rule scheduling](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/core/state_machine.rs#L135-L727)
in Python under the [upstream MIT notice](LICENSE.hegel). Clones share
the ID allocator. Each worker tracks its own rule eligibility.
The [single-block encoder](hegel/short_deflate.py) now handles the long
retry histories up to 32 KiB ([miniz notice](LICENSE.miniz)).
Larger inputs still use the standard library fallback.

[Results](../../properties/README.md#python-pool-and-machine-repair)
cover controlled schedules. The clock prefix uses worker assignment
time. Comparisons exclude elapsed milliseconds. The nondeterministic
fallback counts matches in five replays and does not build a graph.

For [strict confirmation](../../properties/README.md#strict-final-observations-f528)
the Python backend captures the last visit independently of the generation
mask and delivers it after checking status and origin. The regression
compares the visit number and feature payload on the actual replay.
Quiet retry scheduling and graph replay remain open.

At case completion the frontend closes outstanding observation spans at
each stream’s local position. [F99](../../properties/README.md#closing-interrupted-child-spans-f99)
compares the frontend and direct engine on the same child deletions.

[Summary accounting](hegel/run_statistics.py) adapts the pinned
[run statistics](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/run_statistics.rs#L92-L315)
in Python under the [MIT notice](LICENSE.hegel). The native engine
keeps all numeric readings and one occurrence per categorical label
per accepted generated case, independently of the last displayed
feature. Each delivery snapshots current observers. [F529](../../properties/README.md#listener-handoff-f529)
covers joined workers, listener replacement and error recovery.

### Observation files and settings

[Daily JSON Lines output](hegel/observation_files.py) follows
[observability.rs](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/observability.rs#L505-L626)
and the [directory helper](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/sys/mod.rs#L100-L112)
under the [upstream notice](LICENSE.hegel). File output is opt-in.
Use a dedicated directory. Opening a writer can remove files named
`YYYY-MM-DD_testcases.jsonl` or `YYYY-MM-DD_info.jsonl` with dates more
than eight days before the run's UTC day. A failed append disables that
writer for the rest of the run. See [F530](../../properties/README.md#observation-append-order-f530).

Settings recognize the four built-in profiles and apply HEGEL_TEST_CASES
at construction. Workload profile fields can be inspected. The workload
backend, automatic profile selection and general configuration loading
remain incomplete.

### Single integer shrink metadata

[The scalar scheduler](hegel/shrink.py) adapts the pass order and
repeat rules from pinned libhegel
[mod.rs](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/mod.rs#L735-L879)
and [scheduling.rs](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/shrinker/scheduling.rs#L149-L247)
under the [MIT notice](LICENSE.hegel). Passes that cannot act on one
integer still consume an invocation. Candidate numbering follows
[test_runner.rs](https://github.com/hegeldev/hegel/blob/d5c3c7388768de8c039a46bc09edb44344ec438f/libhegel/src/native/test_runner.rs#L3483-L3499)
before cache lookup. [Delivery](hegel/_native.py) attaches the verdict
after the property returns. Both Python APIs use native Python code.
The direct worker has no public observation callback.

[Comparisons](../../properties/README.md#scalar-shrink-metadata-repair)
cover deterministic fast sweeps on stable bounded integer programs.
Nested streams, pairs, lists, floats, changing draw shapes and multiple
simultaneous failures do not have equivalent pass coverage.
