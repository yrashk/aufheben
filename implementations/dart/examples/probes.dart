import '../lib/hegel.dart';

void main() {
  for (final divisor in [1, 3]) {
    print('Keep multiples of $divisor');
    var shown = 0;
    checkReadingTotal(
      maximum: 5,
      seed: 0,
      cases: 2,
      failAt: 0,
      failThrough: 0,
      multipleOf: divisor,
      shrink: true,
      observe: (event) {
        if (event.phase == 'shrink' && shown++ < 3 || event.phase == 'final') {
          print('${event.tape}  ${event.verdict}');
        }
      },
    );
  }
}
