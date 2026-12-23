import '../lib/hegel.dart';

void main() {
  final packet = integerRecording([2, 3, 4, 8].map(BigInt.from).toList());
  final (readings, tc) = replayCounted(packet, BigInt.from(8), sized: true);
  final total = readings.fold<BigInt>(BigInt.zero, (sum, x) => sum + x);
  print('$readings total $total');
  print('${tc.choices.length} choices consumed');
}
