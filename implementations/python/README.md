# Python

<!-- manual:2 -->

A range picker lets users choose both endpoints. Can it return a value outside the
range they chose?

## Set up

Use Python 3.11 or newer. Running beside the local package with `-S` keeps unrelated
installed packages out of the example. Start at the repository root.

```sh
cd implementations/python
```

## Write a property

Create `picker.py`.

```python
import hegel
from hegel import generators as g

@hegel.test(seed=42, test_cases=100, database=None)
def check(tc):
    a = tc.draw(g.integers(-100, 0))
    b = tc.draw(g.integers(0, 100))
    # Use the first two draws as bounds for the third, including equal endpoints.
    assert a <= tc.draw(g.integers(a, b)) <= b

check()
```

The decorator supplies a fresh test case on each trial. The third draw uses the two
earlier values as its inclusive bounds.

## Run it

```sh
python3 -S picker.py
```

All 100 trials pass and the script exits silently.

## See it fail

Use `a < tc.draw(g.integers(a, b)) < b` instead. Run again. The first range is [0,
0], so the only possible answer is zero. Restore both inclusive comparisons.

## Try it yourself

Change the lower endpoint to a draw from 1 through 10. Draw the upper endpoint from
that value through 100 to keep every interval valid.

## Test a function

Create `prices.py`. Check that rounding a nonnegative price down to a whole dollar
never increases it.

```python
import hegel
from hegel import generators as g


def dollars(cents):
    return cents // 100


@hegel.test(seed=42, test_cases=100, database=None)
def check_price(tc):
    # Generate whole cents to make the rounding error exactly measurable.
    cents = tc.draw(g.integers(0, 9999))
    assert 0 <= cents - 100 * dollars(cents) < 100


check_price()
```

```sh
python3 -S prices.py
```

Silence means the discarded change was always between 0 and 99 cents. Add one to the
return value. At zero cents, the function now charges a dollar.

## What could still pass?

For integer results, exactly one whole-dollar value leaves between 0 and 99 cents. Python also permits a float result. Changing `//` to `/` can make the remainder zero while returning fractional dollars. Require `type(dollars(cents)) is int` as well.

## Repeat a failure

With the extra dollar still in place, put
`@hegel.reproduce_failure("AAEAAAAACgEAAAAA")` between the `@hegel.test`
line and `def check_price(tc):`. Run `python3 -S prices.py`. The recording
selects zero cents directly and the assertion fails again.

Remove the extra dollar and run once more. `DidNotReproduce` means the
recorded price now passes. Remove the replay decorator to check all 100
prices again.
