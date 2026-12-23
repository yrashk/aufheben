import 'lib/hegel.dart';

void main() {
  final failure = check((tc) => !tc.boolean(), seed: 42, cases: 9);
  if (failure?.choices.single['value'] != true)
    throw StateError('missing counterexample');
  final seen = <int>[];
  check(
    (tc) {
      seen.add(tc.integer(-5, 7));
      return true;
    },
    seed: 42,
    cases: 2,
  );
  if (seen.join(',') != '0,-2') throw StateError('$seen');
  if (check((tc) => tc.integer(7, 7) == 7, seed: 0) != null)
    throw StateError('singleton');

  for (final p in [0.706340004723616, 0.7063400047236161]) {
    check(
      (tc) {
        if (tc.boolean(p) != (p == 0.7063400047236161))
          throw StateError('threshold');
        return true;
      },
      seed: 1543962,
      cases: 1,
    );
  }

  List<bool> suffix(double? p) {
    final words = <bool>[];
    check(
      (tc) {
        if (p != null) {
          tc.boolean(p);
          if (tc.choices.first['was_forced'] != (p == 0 || p == 1))
            throw StateError('forced');
        }
        words.addAll(List.generate(4, (_) => tc.boolean()));
        return true;
      },
      seed: 42,
      cases: 8,
    );
    return words;
  }

  final plain = suffix(null).join();
  final shifted = suffix(double.minPositive).join();
  if (plain != suffix(0).join() ||
      plain != suffix(1).join() ||
      shifted != suffix(.5).join() ||
      plain == shifted)
    throw StateError('word consumption');

  final rows = <List<Object>>[];
  checkBooleans(
    [
      [.5, 0],
      [.5, 0],
    ],
    (row, tc) {
      rows.add(row);
      if (!tc.choices[1]['was_forced'] || !tc.choices[3]['was_forced']) {
        throw StateError('forced copy');
      }
      return true;
    },
    seed: 1465921,
    cases: 11,
  );
  if (rows.length != 11 ||
      rows.last.toString() != '[[false, false], [true, false]]') {
    throw StateError('wrong block copy: ${rows.last}');
  }

  for (final sign in [-1, 1]) {
    final bounds = sign == 1 ? (65, 68) : (-68, -65);
    rows.clear();
    checkProduct(
      [
        [.5, (33, 36)],
        [.5, bounds],
      ],
      (row, tc) {
        rows.add(row);
        return true;
      },
      seed: 1,
      cases: 11,
    );
    if (rows.length != 11 ||
        rows.last.toString() != '[[false, 35], [false, ${66 * sign}]]')
      throw StateError('wrong copied integer');
  }
}
