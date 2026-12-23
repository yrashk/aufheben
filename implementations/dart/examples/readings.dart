import '../lib/hegel.dart';

void main() {
  var sample = 0;
  final status = generateCounted(
    (readings) {
      sample++;
      if (sample >= 10) print('$sample  $readings');
    },
    maximum: 8,
    seed: 0,
    cases: 11,
  );
  print(status);
}
