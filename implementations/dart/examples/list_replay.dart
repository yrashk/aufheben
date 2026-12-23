import '../lib/hegel.dart';

void main() {
  const receipt = 'AXicY2YAAi5GIMEOoTgZuJiA1H8GAAT4ATU=';
  final (prices, tc) = replayIntegerList(
    receipt,
    BigInt.zero,
    BigInt.from(9),
    length: 2,
  );
  final total = prices.fold(BigInt.zero, (a, b) => a + b);
  print('$prices cost $total cents');
  print('${tc.choices.length} choices');
  print(integerRecording(prices));
}
