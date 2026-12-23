# More examples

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
up to four tries of its own. See the [standalone test](../test_frontend.py).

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

The [standalone test](../test_frontend.py) checks the attempts and recording.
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
[regression test](../test_engine.py) also checks the complete string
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
`[2, 1, 1]` and the alarm stays silent. The [native test](../test_frontend.py)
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
