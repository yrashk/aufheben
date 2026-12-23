import '../lib/hegel.dart';

void main() {
  checkReadingTotal(
    maximum: 10,
    seed: 275,
    cases: 1,
    failAt: 1,
    shrink: true,
    observe: (step) {
      if (step.phase == 'generate' || step.accepted) {
        final readings = step.tape.skip(1).toList();
        print('$readings');
      }
    },
  );
}
