import '../lib/hegel.dart';

void main() {
  for (final shared in [false, true]) {
    var interrupted = 0;
    checkReadingCount(
      seed: 2,
      cases: 2,
      maximum: 4,
      minimumExclusive: 4,
      allowEmpty: true,
      sized: shared,
      observe: (event) {
        if (event.verdict == 'interrupted') interrupted++;
        if (event.phase == 'final') {
          print('${event.tape}  $interrupted interrupted attempts');
        }
      },
    );
  }
}
