# Checking properties in Dart

## Pick an index that fits

Choose a positive length, then draw an index using that length. The upper
bound is one less than the length. Run `dart example.dart` in this directory.

```dart
import 'lib/hegel.dart';

void main() {
  final failure = check(
    (tc) {
      final length = tc.integer(1, 20);
      final index = tc.integer(0, length - 1);
      return index < length;
    },
    seed: 42,
    cases: 100,
  );
  print(failure?.choices ?? 'Passed');
}
```

### What to expect

The program prints `Passed`. Change the comparison to `index > 0` and the very
first case exposes length 1 and index 0.

---

## Using the runner

`check` calls the property once per case and stops on the first false
result. A null return means all cases passed. Use the same seed, case
count and draw order to repeat the run. With only one case the runner
starts randomly. A larger budget starts with the simplest legal values.

| Draw | Range |
| --- | --- |
| `tc.boolean()` | False or true with equal probability |
| `tc.boolean(p)` | Probability of true from 0 through 1 |
| `tc.integer(lo, hi)` | Inclusive, at most 256 values inside −255 to 255 |

For example, `tc.boolean(0.25)` is true with probability one quarter.
At 0 and 1 the result is forced and the next draw uses the same random
word it would have seen without that call. A tiny positive probability
still consumes a word even when its 64-bit threshold rounds down to zero.

This first version records the failing choices. Shrinking and blob replay
remain open. It requires native 64-bit Dart integer operations.

## Draw a pair

Both calls use the same test case. The first value is always true. Because
that draw is forced, the second value is exactly what a fair draw alone
would have returned for this seed.

```dart
check((tc) {
  final pair = (tc.boolean(1), tc.boolean());
  return pair.$1;
}, seed: 42, cases: 8);
```

The JSON worker also generates nested tuples of Booleans and small
integers through case ten. Later cases can copy earlier choices, which
this runner does not yet implement.

## Verify the package

```sh
dart analyze
dart test.dart
```

For single Boolean and bounded integer generation, Dart 3.14.5 matched 160 fresh programs of each kind at
seed 1462931 with varied budgets.
