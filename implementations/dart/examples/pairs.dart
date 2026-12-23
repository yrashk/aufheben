import '../lib/hegel.dart';

void main() {
  for (final group in [1, 2]) {
    var shown = false;
    checkReadingCount(
      maximum: 4,
      seed: 1,
      cases: 8,
      ignoreBelow: 2,
      minimumExclusive: 4,
      multipleOf: group,
      observe: (event) {
        if (!shown && event.tape.first == 1) {
          print('Group $group  ${event.tape}  ${event.verdict}');
          shown = true;
        }
        if (event.phase == 'final') print('Smallest failure  ${event.tape}');
      },
    );
  }
}
