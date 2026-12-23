import '../lib/hegel.dart';

void main() {
  for (final upper in [null, 1]) {
    print(upper == null ? 'Any signal' : 'Exactly one');
    checkReadingTotal(
      maximum: 2,
      seed: 42,
      cases: 16,
      failAt: 1,
      failThrough: upper,
      shrink: true,
      observe: (e) {
        if (e.phase == 'shrink') {
          print('${e.tape}  ${e.verdict}${e.accepted ? "  kept" : ""}');
        }
      },
    );
  }
}
