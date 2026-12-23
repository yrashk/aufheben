import '../lib/hegel.dart';

void main() {
  final hour = (BigInt.zero, BigInt.from(23));
  final failure = checkProduct(
    [hour, hour, const BetweenPrevious()],
    (values, tc) {
      final [a, b, meeting] = values.cast<BigInt>();
      return a <= meeting && meeting <= b || b <= meeting && meeting <= a;
    },
    seed: 42,
    cases: 32,
  );
  print(failure?.choices ?? 'Passed');
}
