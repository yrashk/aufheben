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
/// readings. Set [allowEmpty] to exempt empty samples, or [ignoreBelow]
/// to exempt a range of small counts. Filters run before the length check.
String checkReadingCount({
  required int maximum,
  required int seed,
  required int cases,
  int minimumExclusive = 0,
  bool allowEmpty = false,
  int ignoreBelow = 0,
  int multipleOf = 1,
  bool sized = false,
  required void Function(CountedEvent) observe,
}) {
  if (minimumExclusive < 0) throw ArgumentError.value(minimumExclusive);
  if (multipleOf < 1 || ignoreBelow < 0)
    throw ArgumentError('Invalid count bounds');
  final start = max(ignoreBelow, allowEmpty ? 1 : 0);
  // Search the small domain directly, even for a very large divisor.
  if (maximum < 0 || maximum > 65) throw ArgumentError.value(maximum);
  var size = start;
  while (size <= maximum && size % multipleOf != 0) {
    size++;
  }
  if (size <= minimumExclusive &&
      size <= maximum &&
      size > 0 &&
      (maximum > 10 || size > 2)) {
    throw UnsupportedError(
      'Nonempty reductions support one or two readings and a maximum through ten',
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
        : n >= start && n <= minimumExclusive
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
    failFrom: start,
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
  if (size > 0) {
    final retained = initial.sublist(1, size + 1);
    final zeros = List.filled(size, 0);
    final bound = limit(size);
    emit([0], 'shrink');
    final singles = <int>{};
    if (size == 2) {
      // First reuse the prefix, then try three random continuations.
      for (var i = 0; i < 4; i++) {
        final x = i == 0
            ? retained.first
            : TestCase._(parent.spawn()).integer(0, maximum);
        singles.add(x);
        emit([1, x], 'shrink');
      }
    }
    if (n > size) emit([size, ...retained], 'shrink', accepted: true);
    for (var i = 0; i < size; i++) {
      if (retained[i] != 0)
        emit([size, ...(List.of(retained)..[i] = 0)], 'shrink');
    }
    if (size == 2) {
      void shorter(int x) {
        if (x <= bound && singles.add(x)) emit([1, x], 'shrink');
      }

      if (retained.first == 2) shorter(1);
      if (retained.every((x) => x != 0))
        emit([2, 0, 0], 'shrink', accepted: true);
      // Deletion and redistribution, then lower-and-bump offsets.
      for (final x in [0, 1, 2, 4, 3, 7, 8, bound]) {
        shorter(x);
      }
    }
    // Each position caches complete probes independently. Incomplete
    // proposals remain eligible on the next pass.
    final known = [
      for (final x in retained) {x},
    ];
    void elements(Iterable<int> values, {bool reserve = false}) {
      for (var i = 0; i < size; i++) {
        for (final value in values) {
          if (!known[i].add(value)) continue;
          if (reserve) parent.spawn();
          emit([size, ...(List.of(zeros)..[i] = value)], 'shrink');
        }
      }
    }

    final changed = retained.any((x) => x != 0);
    for (var sweep = 0; sweep < (changed ? 2 : 1); sweep++) {
      for (final count in {size + 1, maximum}) {
        if (count <= size || count > maximum) continue;
        final child = TestCase._(parent.spawn());
        emit([
          count,
          ...zeros,
          ...List.generate(count - size, (_) => child.integer(0, limit(count))),
        ], 'shrink');
      }
      elements([1, bound], reserve: true);
      for (var retry = 0; retry < 6; retry++) {
        for (var k = size + 1; k <= min(maximum, size + 5); k++) {
          if (k != size + 1 && k != maximum && (k != n || changed))
            emit([k, ...zeros], 'shrink');
          if (limit(k) != bound) {
            for (var repair = 0; repair < 5; repair++) {
              final child = TestCase._(parent.spawn());
              emit([
                k,
                ...List.generate(size, (_) => child.integer(0, limit(k))),
              ], 'shrink');
            }
          }
        }
        elements(Iterable.generate(min(bound, 5), (i) => i + 1));
      }
    }
    emit([size, ...zeros], 'final');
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
