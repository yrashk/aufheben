import '../lib/hegel.dart';

void main() {
  for (final shared in [false, true]) {
    checkReadingTotal(
      maximum: 10,
      seed: 275,
      cases: 1,
      failAt: 13,
      sized: shared,
      observe: (event) {
        if (event.phase == 'generate') {
          final readings = event.tape.skip(1).toList();
          print('$readings  ${event.verdict}');
        }
      },
    );
  }
}
