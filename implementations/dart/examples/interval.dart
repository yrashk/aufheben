import '../lib/hegel.dart';

void main() {
  final failure = check(
    (tc) {
      final x = tc.floating(
        width: 32,
        low: 1,
        high: 1 + 2 / 8388608,
        excludeLow: true,
        excludeHigh: true,
      );
      return x == 1 + 1 / 8388608;
    },
    seed: 42,
    cases: 24,
  );
  print(failure?.choices ?? 'Passed');
}
