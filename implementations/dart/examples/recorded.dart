import '../lib/hegel.dart';

void main() {
  final start = BigInt.one << 160;
  final blob = integerBlob(start + BigInt.one);
  final (value, _) = replayInteger(blob, start, start + BigInt.two);
  print(value - start);
  print(value >= start + BigInt.one);
  print(value >= start + BigInt.two);
}
