import '../lib/hegel.dart';

void main() {
  checkReadingCount(
    maximum: 17,
    seed: 0,
    cases: 2,
    observe: (event) {
      if (event.tape.first == 17 || event.phase == 'final') {
        final supplied = event.tape.length - 1;
        print(
          '${event.phase}  $supplied of ${event.tape.first}  ${event.verdict}',
        );
      }
    },
  );
}
