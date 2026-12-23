# Maintenance

## Verify the package

```sh
dart analyze
dart test.dart
```

For single Boolean and bounded integer generation, Dart 3.14.5 matched 160 fresh programs of each kind at
seed 1462931 with varied budgets.

## Filtered trials

Run `dart examples/quota.dart` and `dart --enable-asserts test.dart`. The quota
example accepted two inputs and rejected 659. Enabling the early health
check stopped after 50 rejections. The callback returns null to reject,
false to report a failure and true to count a valid trial. The first
failure is retained without a shrink search. Both manual examples and
their suggested changes were checked again after sharing the budget loop.

## Filtering a mapped value

The worker passes the compiled affine generator to checkFiltered. Test
with affine_filter.py and filter_budget.py from properties. Failures with
a shrink search remain outside this generation check. The analyzer and
assertion suite passed. The manual examples passed and both edits exposed
a length of one.

## Changing an integer formula during replay

The worker reports a nonreproducing replay when the scalar filter
rejects the mapped value. A completed, passing callback still returns
its event and the recording of the choices it consumed.

From properties, run projection_replay.py with this worker and
`--subset rejected` to compare an accepted multiple with the same
choice mapped one unit higher. Both manual exercises and their
documented mutations were checked alongside the worker.
