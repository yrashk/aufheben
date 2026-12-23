# Dart

<!-- manual:2 -->

A list index depends on the length of the list. Generate both together so even a
one-element list gets a valid index.

## Set up

Use the Dart 3 SDK. Start at the repository root.

```sh
cd implementations/dart
```

## Write a property

Open [examples/example.dart](examples/example.dart).

```dart
import '../lib/hegel.dart';

void main() {
  final failure = check(
    (tc) {
      final length = tc.integer(1, 20);
      // The upper endpoint is inclusive, so stop one short of the length.
      final index = tc.integer(0, length - 1);
      return index < length;
    },
    seed: 42,
    cases: 100,
  );
  print(failure?.choices ?? 'Passed');
}
```

The callback returns true when the index fits. Subtracting one keeps the last index
inside the list.

## Run it

```sh
dart examples/example.dart
```

The program prints `Passed` after 100 trials.

## See it fail

Replace `index < length` with `index > 0`. Run again. A length of one forces index
zero, so the program prints the failing choices. Restore the original comparison.

## Try it yourself

Check that counting back from the last index also gives a valid index. Try `length -
1 - index`.

## Test a function

Open [examples/wrap.dart](examples/wrap.dart) to check that moving forward from the last item returns to the
start.

```dart
import '../lib/hegel.dart';

int next(int index, int length) => (index + 1) % length;

void main() {
  final failure = check((tc) {
    // A positive length makes the last position a legal starting point.
    final length = tc.integer(1, 20);
    return next(length - 1, length) == 0;
  }, seed: 42, cases: 100);
  print(failure?.choices ?? 'Passed');
}
```

```sh
dart examples/wrap.dart
```

Expect `Passed`. Remove `% length` and a list of length one gives index one instead
of zero.

## What could still pass?

A function that always returns zero passes the wraparound check. Draw an index from zero through length minus one and require the next index to advance by one whenever the current index is below the last.

## Repeat a failure

You can replay the length draw separately from the check. In `examples/wrap.dart`,
replace the body of `main` with these three lines in order.

1. `final (raw, _) = replayInteger('AAEAAAAACgEAAAAB', BigInt.one, BigInt.from(20));`
2. `final length = raw.toInt();`
3. `print(next(length - 1, length));`

Run `dart examples/wrap.dart`. The recorded length is one. Without wraparound the
program prints `1`. Restore `% length` and it prints `0`. Restore the original
`main` to test other lengths.
