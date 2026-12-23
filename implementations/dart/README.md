# Checking properties in Dart

Draw a list length, then draw an index that must fit it. The second draw
uses the length chosen in the same test case.

```dart
import 'lib/hegel.dart';

void main() {
  final failure = check((tc) {
    final length = tc.integer(1, 20);
    final index = tc.integer(0, length - 1);
    return index < length;
  }, seed: 42, cases: 100);
  print(failure?.choices ?? 'Passed');
}
```

Save this as `example.dart` here and run `dart example.dart` on the Dart VM.
It prints `Passed`. Replace the final comparison with `index > 0` and rerun.
The first case has length 1 and index 0. The printed choices include the
bounds that made zero the only legal index.

## Using the runner

`check` calls the property once per case and stops on the first false
result. A null return means all cases passed. Use the same seed, case
count and draw order to repeat the run. With only one case the runner
starts randomly. A larger budget starts with the simplest legal values.

| Draw | Range |
| --- | --- |
| `tc.boolean()` | False or true with equal probability |
| `tc.integer(lo, hi)` | Inclusive, at most 256 values inside −255 to 255 |

This first version records the failing choices. Shrinking and blob replay
remain open. It requires native 64-bit Dart integer operations.

## Verify the package

```sh
dart analyze
dart test.dart
```

The JSON-lines worker supports single Boolean and bounded integer
generation. Dart 3.14.5 matched 160 fresh programs of each kind at
seed 1462931 with varied budgets.
