# Maintenance

## Verify the package

```sh
dart analyze
dart test.dart
```

For single Boolean and bounded integer generation, Dart 3.14.5 matched 160 fresh programs of each kind at
seed 1462931 with varied budgets.

## Filtered trials

Run `dart quota.dart` and `dart --enable-asserts test.dart`. The quota
example accepted two inputs and rejected 659. Enabling the early health
check stopped after 50 rejections. The callback returns null to reject,
false to report a failure and true to count a valid trial. The first
failure is retained without a shrink search. Both manual examples and
their suggested changes were checked again after sharing the budget loop.
