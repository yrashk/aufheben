import 'lib/hegel.dart';

void main() {
  final failure = check((tc) => !tc.boolean(), seed: 42, cases: 9);
  if (failure?.choices.single['value'] != true)
    throw StateError('missing counterexample');
  final seen = <int>[];
  check(
    (tc) {
      seen.add(tc.integer(-5, 7));
      return true;
    },
    seed: 42,
    cases: 2,
  );
  if (seen.join(',') != '0,-2') throw StateError('$seen');
  if (check((tc) => tc.integer(7, 7) == 7, seed: 0) != null)
    throw StateError('singleton');
}
