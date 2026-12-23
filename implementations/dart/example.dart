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
