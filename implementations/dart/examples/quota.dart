import '../lib/hegel.dart';

void main() {
  final result = checkFiltered(
    (tc) {
      final items = tc.integer(1, 1000);
      // A partial crate is outside the domain. Returning false would fail the test.
      if (items % 1000 != 0) return null;
      return (items ~/ 1000) * 1000 == items;
    },
    seed: 7,
    cases: 11,
    suppressFilter: true,
  );
  print(
    '${result.status} after ${result.passed} valid and ${result.rejected} rejected',
  );
}
