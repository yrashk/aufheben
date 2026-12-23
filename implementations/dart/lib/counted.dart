part of 'hegel.dart';

/// One callback during minimization. The tape starts with the count.
/// An interrupted probe contains only the readings it could actually draw.
typedef CountedEvent = ({
  List<int> tape,
  TestCase testCase,
  String phase,
  String verdict,
  bool accepted,
});

/// Check that each accepted sample contains more than [minimumExclusive]
/// readings. Set [allowEmpty] to exempt empty samples. In that case the
/// smallest counterexample has one reading, with value zero.
String checkReadingCount({
  required int maximum,
  required int seed,
  required int cases,
  int minimumExclusive = 0,
  bool allowEmpty = false,
  int multipleOf = 1,
  bool sized = false,
  required void Function(CountedEvent) observe,
}) {
  if (minimumExclusive < 0) throw ArgumentError.value(minimumExclusive);
  if (allowEmpty &&
      (maximum < 1 ||
          maximum > 10 ||
          minimumExclusive < 1 ||
          multipleOf != 1)) {
    throw ArgumentError(
      'A nonempty minimum needs an unfiltered maximum of 1..10 and a positive threshold',
    );
  }
  final parent = _Stream.seeded(seed);
  int limit(int n) => sized && n > 0 ? maximum ~/ n : maximum;
  void emit(
    List<int> xs,
    String phase, {
    bool accepted = false,
    TestCase? generated,
  }) {
    final n = xs.first;
    final tc = generated ?? TestCase._(null);
    if (generated == null) {
      for (var i = 0; i < xs.length; i++) {
        tc._wide(
          BigInt.zero,
          BigInt.from(i == 0 ? maximum : limit(n)),
          BigInt.from(xs[i]),
        );
      }
    }
    final verdict = xs.length <= n
        ? 'interrupted'
        : n % multipleOf != 0
        ? 'reject'
        : (!allowEmpty || n > 0) && n <= minimumExclusive
        ? 'fail'
        : 'pass';
    observe((
      tape: List<int>.unmodifiable(xs),
      testCase: tc,
      phase: phase,
      verdict: verdict,
      accepted: accepted,
    ));
  }

  late List<int> initial;
  final status = _generateCounted(
    parent,
    (_) {},
    maximum: maximum,
    cases: cases,
    sized: sized,
    multipleOf: multipleOf,
    failThrough: minimumExclusive,
    failFrom: allowEmpty ? 1 : 0,
    observe: (tc, xs, _) {
      initial = xs;
      emit(xs, 'generate', generated: tc);
    },
  );
  if (status != 'fail') return status;
  for (var i = 0; i < 5; i++) {
    emit(initial, 'unreported');
  }
  final n = initial.first;
  if (allowEmpty) {
    final first = initial[1];
    emit([0], 'shrink');
    if (n > 1) emit([1, first], 'shrink', accepted: true);
    if (first != 0) emit([1, 0], 'shrink');

    // The first reading has already been tested. A restarted sweep
    // remembers complete probes, but retries interrupted ones.
    final seen = {first};
    void element(int value, {bool reserve = false}) {
      if (!seen.add(value)) return;
      if (reserve) parent.spawn();
      emit([1, value], 'shrink');
    }

    for (var sweep = 0; sweep < (first == 0 ? 1 : 2); sweep++) {
      for (final count in {2, maximum}) {
        if (count < 2 || count > maximum) continue;
        final child = TestCase._(parent.spawn());
        emit([
          count,
          0,
          ...List.generate(count - 1, (_) => child.integer(0, limit(count))),
        ], 'shrink');
      }
      element(1, reserve: true);
      element(maximum, reserve: true);
      for (var retry = 0; retry < 6; retry++) {
        for (var k = 2; k <= min(maximum, 6); k++) {
          if (k != 2 && k != maximum && (k != n || first != 0))
            emit([k, 0], 'shrink');
          if (limit(k) != limit(1)) {
            for (var repair = 0; repair < 5; repair++) {
              final child = TestCase._(parent.spawn());
              emit([k, child.integer(0, limit(k))], 'shrink');
            }
          }
        }
        for (var value = 1; value <= min(maximum, 5); value++) {
          element(value);
        }
      }
    }
    emit([1, 0], 'final');
    return status;
  }
  // Coarse probes try each small choice. For a large leading count,
  // simplify repeated readings together before reducing the count.
  if (n > 10) {
    for (var i = 1; i < initial.length; i++) {
      if (initial[i] > 0 && initial[i] <= 10) {
        emit(List.of(initial)..[i] = 0, 'shrink');
      }
    }
    final best = List.of(initial);
    for (final value in initial.toSet()) {
      if (value == 0 || initial.indexOf(value) == initial.lastIndexOf(value))
        continue;
      if (value == n) break;
      for (var i = 1; i < best.length; i++) {
        if (best[i] == value) best[i] = 0;
      }
      emit(best, 'shrink', accepted: true);
    }
  }
  if (n != 0) emit([0], 'shrink', accepted: n > 10);
  // Adopting a smaller tape restarts the sweep. Only endpoint probes
  // receive a fresh child and up to sixteen continuation choices.
  for (var sweep = 0; sweep < (n > 10 ? 2 : 1); sweep++) {
    if (maximum > 0) {
      for (final count in {1, maximum}) {
        final child = TestCase._(parent.spawn());
        final suffix = List.generate(
          min(count, 16),
          (_) => child.integer(0, limit(count)),
        );
        emit([count, ...suffix], 'shrink');
      }
    }
    for (var retry = 0; retry < 6; retry++) {
      for (var k = 2; k < min(maximum, 6); k++) {
        if (k != n) emit([k], 'shrink');
      }
    }
  }
  emit([0], 'final');
  return status;
}
