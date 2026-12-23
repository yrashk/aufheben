import '../lib/hegel.dart';

void main() {
  final digit = (BigInt.zero, BigInt.from(9));
  final even = MappedInteger(digit, (n) => n * BigInt.two);
  final odd = MappedInteger(digit, (n) => n * BigInt.two + BigInt.one);
  checkProduct(
    [even, odd],
    (row, tc) {
      final raw = tc.choices.map((node) => node['value']).toList();
      print('$raw -> $row');
      return (row.first as BigInt).isEven && (row.last as BigInt).isOdd;
    },
    seed: 0,
    cases: 11,
  );
}
