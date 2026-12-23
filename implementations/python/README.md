# Native Python port

## Draw inside an interval

Draw a nonpositive lower bound and a nonnegative upper bound. Pass both values
to the next generator in the same test case.

[Install in a virtual environment](#install-in-a-virtual-environment)

```python
import hegel
from hegel import generators as g

@hegel.test(seed=42, test_cases=100, database=None)
def check(tc):
    a = tc.draw(g.integers(-100, 0))
    b = tc.draw(g.integers(0, 100))
    assert a <= tc.draw(g.integers(a, b)) <= b

check()
```

### What to expect

The check returns silently. Replace the inclusive comparisons with strict ones
and the first interval, [0, 0], exposes the mistake.

---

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

## Can a failure come back on the third try?

Suppose a bug appears only on the third call. The recording below stores
two numbers, 2 and 1. Apply the same discount formula to both and see
which values reach the property each time.

```python
import hegel
from hegel import generators as g

seen = []
price = g.integers(-9, 9).map(lambda x: 2 - 2*x)

def check(tc):
    pair = tc.draw(g.tuples(price, price))
    seen.append(pair)
    if len(seen) == 3:
        raise ValueError(pair)

try:
    hegel.run(check, database=None, test_cases=1,
              reproduce_blob="AAIAAAAACgEAAAACAAoBAAAAAQ==")
except ValueError:
    print(seen)
```

You should see `[(-2, 0), (-2, 0), (-2, 0)]`. Each attempt starts
at the beginning of the recording. The inputs repeat, while the list
outside the callback remembers how many times it ran.

Change 3 to 5. The runner raises `hegel.DidNotReproduce` after four
attempts. The one-case budget controls generation. A V1 recording gets
up to four tries of its own. See the [standalone test](test_frontend.py).

## Shrink two prices to the first failing pair

Suppose a checkout rejects any price pair at or above `(5, 3)`. Python
compares the first prices, then breaks ties with the second. Each price
is twice a quantity plus one. Negative quantities represent returns.

```python
import hegel
from hegel import generators as g

price = g.integers(-9, 9).map(lambda n: 2*n + 1)

def checkout(tc):
    prices = tc.draw(g.tuples(price, price))
    if prices >= (5, 3):
        raise ValueError(prices)

try:
    hegel.run(checkout, database=None, seed=42, test_cases=20)
except ValueError as failure:
    print(failure.args[0])
```

The first failure is `(13, -1)`. The runner tries 45 changes and keeps
three. Here is the path to the printed result.

| Step | Quantities | Prices | Why checkout still fails |
| --- | --- | --- | --- |
| First failure | 6, −1 | 13, −1 | 13 exceeds 5 |
| Clear the return | 6, 0 | 13, 1 | The first price stays at 13 |
| Halve the first quantity | 3, 0 | 7, 1 | 7 still exceeds 5 |
| Move one item across | 2, 1 | 5, 3 | Both prices meet the boundary |

Why stop there? Lower the second quantity to zero and checkout sees
`(5, 1)`, which passes. Try changing the cutoff to `(5, 4)`. This time you get
`(7, 1)`. With the first price fixed at 5, the runner tries second prices
1, 3 and −1. All pass. A pair of `(5, 5)` would fail, but the runner never
tries it. A shrunk example can still have a smaller failing neighbor.

The [standalone test](test_frontend.py) checks the attempts and recording.
[Replay the pair with a different price rule](README.md#can-a-failure-come-back-on-the-third-try)
to see which values the recording keeps.

## Swap items between two baskets

One basket holds 17 items. The other holds five. Let each pair of prices
reflect a discount, four for the first basket and three for the second.
What happens when the runner tries to put 11 items in the smaller basket?

```python
import hegel
from hegel import generators as g

large = g.integers(0, 17).map(lambda n: n - 4)
small = g.integers(0, 5).map(lambda n: n - 3)

def checkout(tc):
    prices = tc.draw(g.tuples(large, small))
    if prices >= (-3, -2):
        raise ValueError(prices)

try:
    hegel.run(checkout, database=None, seed=1473982, test_cases=32)
except ValueError as failure:
    print(failure.args[0])
```

The first failure comes from quantities `(11, 5)`. Follow the first four
shrink attempts in the [recorded comparison](../../properties/unequal_pairs.py).

| Quantities | Prices | What happened |
| --- | --- | --- |
| 11, 0 | 7, −3 | A preliminary check still fails |
| 0, 0 | −4, −3 | Checkout passes with both baskets empty |
| 0, 5 | −4, 2 | Checkout passes with the first basket empty |
| 0, 1 | −4, −2 | Swapping 11 and 0 puts one item in the small basket |

The runner reuses the first attempt when it later needs a simpler
failure. During the swap, 11 is outside the second interval. The runner
tries the next choice after zero, which is one. The final failure uses
one item in each basket and prints `(-3, -2)`.

Replay is stricter. If you replay that final recording with a second
basket of capacity zero, the recorded one no longer fits. The runner
reports that it could not reproduce the failure.

## Will saving the same readings produce the same bytes?

The first and last reading below are identical. The recording places
them 8,171 bytes apart. The writer can refer back to the first reading
when it reaches the last.

Run this in the package directory with `python -S`. It uses the local
recording codec and needs no reference installation.

```python
from hegel.wire import blob, choices

readings = [65600] + [1] * 14 + [128] * 1008 + [65600]
tape = [len(readings), *readings]
saved = blob(tape)
print(len(readings), len(saved))
assert list(choices(saved)) == tape
assert blob(list(choices(saved))) == saved
```

Expect `1024 88`. The second number is the length of the base64 string.
The uncompressed body takes 8,192 bytes. The
[regression test](test_engine.py) also checks the complete string
against the pinned writer. A successful round trip alone would miss
a change of compression format.

## What does a two-item receipt cost?

A till records `[2, 3, 4, 8]`. The cashier says the two items cost seven
in total. Can a stale price in the fourth slot change the result?
Run this in the package directory with `python -S`.

```python
from hegel.engine import replay
from hegel.wire import blob

receipt = blob([2, 3, 4, 8])
rule = dict(kind="counted-sum", lo=0, hi=8, sized=True, fail_at=7)
for limit in (7, 8):
    event = replay(dict(rule, fail_at=limit), receipt)
    print(limit, event["draws"], event["verdict"])
```

The first number tells replay to read two prices. The 8 goes unused.
Both runs consume `[2, 3, 4]`. The total reaches seven, so the first
check fails. Raising the limit to eight makes the second check pass.
Set `multiple_of=2` on the rule to see the filter reject the odd total.

## Keep the first failing total

A meter trips at 13. To see what triggered it, keep the first packet
that broke the rule. Run this from the package directory with `python -S`.

```python
import hegel
from hegel import generators as g

def alarm(tc):
    n = tc.draw(g.integers(0, 10))
    readings = [tc.draw(g.integers(0, 10)) for _ in range(n)]
    if sum(readings) >= 13:
        raise ValueError(readings)

try:
    hegel.run(alarm, seed=275, test_cases=1, database=None,
              phases=[hegel.Phase.generate])
except ValueError as failure:
    print(failure.args[0])
```

You should see `[7, 3, 3]`. Change the upper bound inside the list
comprehension to `10 // max(n, 1)`. The same seed now gives
`[2, 1, 1]` and the alarm stays silent. The [native test](test_frontend.py)
also checks how often the runner calls the property to confirm a failure.

## Why try a larger packet after reaching zero?

Suppose a meter must report a positive total. An empty packet already
breaks that rule. The shrinker still checks nearby counts.

Run this from the package directory with `python -S`.

```python
import hegel
from hegel import generators as g

def check_meter(tc):
    n = tc.draw(g.integers(0, 5))
    readings = [tc.draw(g.integers(0, 5)) for _ in range(n)]
    assert sum(readings) > 0, readings

try:
    hegel.run(check_meter, seed=0, test_cases=2, database=None)
except AssertionError as failure:
    print("No output", failure.args[0])
```

You should see `No output []`. The property receives an empty list of
readings. The runner records that list as a single count of zero.

To see the full trace, send this line to the worker.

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

Run this from the package directory with `python -S`.

```python
import hegel
from hegel import generators as g

def silent_meter(tc):
    count = tc.draw(g.integers(0, 2))
    readings = [tc.draw(g.integers(0, 2)) for _ in range(count)]
    assert sum(readings) == 0, readings

try:
    hegel.run(silent_meter, seed=42, test_cases=16, database=None)
except AssertionError as failure:
    print("Unexpected signal", failure.args[0])
```

You should see `Unexpected signal [1]`. To follow every attempt, send
the same property to the worker.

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

In the Python example above, change both upper bounds to ten and set
`seed=275, test_cases=1`. Leave the assertion unchanged. With
`phases=[hegel.Phase.generate]` the failure contains `[7, 3, 3]`.
Remove the phase option to see `[1]`.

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
