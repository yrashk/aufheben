import '../lib/hegel.dart';

List<BigInt> offsets(int bits) {
  final start = BigInt.one << bits;
  final seen = <BigInt>[];
  check(
    (tc) {
      final value = tc.bigInteger(start, start + BigInt.from(256));
      seen.add(value - start);
      return true;
    },
    seed: 688,
    cases: 12,
  );
  return seen;
}

void main() {
  print(offsets(200));
  print(offsets(500));
}
