import '../lib/hegel.dart';

void main() {
  for (final count in [2, 3]) {
    final blob = integerRecording([count, 1, 5, 0].map(BigInt.from).toList());
    try {
      final (values, _) = replayCounted(blob, BigInt.from(10), sized: true);
      print('Read $values');
    } on ArgumentError {
      print('Five exceeds the limit of ${10 ~/ count}');
    }
  }
}
