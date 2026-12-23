import '../lib/hegel.dart';

void main() {
  checkReadingCount(
    maximum: 10,
    seed: 275,
    cases: 1,
    ignoreBelow: 3,
    minimumExclusive: 3,
    observe: (event) {
      if (event.phase == 'generate' || event.accepted) {
        print('${event.phase.padRight(8)}  ${event.tape}');
      }
    },
  );
}
