import '../lib/hegel.dart';

void main() {
  const receipt = 'AAUAAAABAAAKAQAAAAcBAAAKAQAAAP4BAA==';
  for (var minimum = 0; minimum <= 2; minimum++) {
    final (prices, tc) = replayBoundedIntegerList(
      receipt,
      BigInt.from(-9),
      BigInt.from(9),
      minimum: minimum,
      maximum: 3,
    );
    print('$prices from ${tc.choices.length} choices');
  }
}
