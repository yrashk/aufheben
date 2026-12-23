import '../lib/hegel.dart';

void main() {
  const blob = 'AAIAAAAACgEAAAACAAoBAAAAAQ==';
  final range = (BigInt.from(-9), BigInt.from(9));
  final (raw, _) = replayIntegers(blob, [range, range]);
  final prices = [for (final x in raw) BigInt.two - BigInt.two * x];
  print(prices);
  if (integerRecording(raw) != blob) throw StateError('The recording changed');
}
