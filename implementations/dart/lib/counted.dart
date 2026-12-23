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
}) => _reducePacket(
  maximum: maximum,
  seed: seed,
  cases: cases,
  minimumExclusive: minimumExclusive,
  allowEmpty: allowEmpty,
  ignoreBelow: ignoreBelow,
  multipleOf: multipleOf,
  sized: sized,
  observe: observe,
);

String _reducePacket({
  bool byTotal = false,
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
  if (size <= minimumExclusive && size <= maximum && size > 0 && maximum > 10) {
    throw UnsupportedError('Nonempty reductions support maxima through ten');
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
    final value = byTotal ? xs.skip(1).fold<int>(0, (a, b) => a + b) : n;
    final verdict = xs.length <= n
        ? 'interrupted'
        : value % multipleOf != 0
        ? 'reject'
        : value >= start && value <= minimumExclusive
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
    byTotal: byTotal,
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
    if (byTotal && (size != 1 || retained.first < 1)) {
      throw UnsupportedError('The first reading must be positive');
    }
    final base = byTotal ? 1 : 0;
    final suffix = List.filled(size, base);
    final bound = limit(size);
    emit([0], 'shrink');
    final seen = <String>{initial.join(',')};
    void attempt(List<int> xs, {bool accepted = false, bool reserve = false}) {
      if (!seen.add(xs.join(','))) return;
      if (reserve) parent.spawn();
      emit(xs, 'shrink', accepted: accepted);
    }

    List<int> empty(int k) => [k, ...List.filled(k, 0)];
    // Each shorter count gets the original prefix and three fresh tails.
    // Retries remain observable even when a tail happens to repeat.
    for (var k = 1; k < size; k++) {
      for (var retry = 0; retry < 4; retry++) {
        final child = retry == 0 ? null : TestCase._(parent.spawn());
        final xs = [
          k,
          ...List.generate(
            k,
            (i) => child == null ? retained[i] : child.integer(0, limit(k)),
          ),
        ];
        seen.add(xs.join(','));
        emit(xs, 'shrink');
      }
    }
    if (n > size) attempt([size, ...retained], accepted: true);
    for (var i = 0; i < size; i++) {
      attempt([size, ...(List.of(retained)..[i] = 0)]);
    }
    if (byTotal && retained.first > 1) {
      if (retained.first != n) {
        for (var i = 0; i < 2; i++) {
          emit([retained.first], 'shrink');
        }
      }
      attempt([1, 1], accepted: true);
    }
    if (size == 2) {
      void shorter(int x) {
        if (x <= bound) attempt([1, x]);
      }

      if (retained.first == 2) shorter(1);
      if (retained.every((x) => x != 0)) attempt(empty(2), accepted: true);
      for (final x in [0, 1, 2, 4, 3, 7, 8, bound]) {
        shorter(x);
      }
    }
    if (size >= 3) {
      var best = [size, ...retained];
      var improved = true;
      while (improved) {
        improved = false;
        for (final x in best.toSet()) {
          if (x == 0) continue;
          final copies = best.skip(1).where((v) => v == x).length;
          if (x == size && copies > 0) {
            for (final k in [size ~/ 2, size - 2, size - 1]) {
              attempt([for (final v in best.take(k + 1)) v == size ? k : v]);
            }
          }
          if (copies >= 2) {
            best = [size, for (final v in best.skip(1)) v == x ? 0 : v];
            attempt(best, accepted: true);
            improved = true;
          }
        }
      }
      for (var i = 1; i <= size; i++) {
        best[i] = 0;
        attempt(best, accepted: true);
      }
      // A longer completed probe with this prefix predicts an overrun.
      for (var i = max(1, size - 8); i < size; i++) {
        final partial = [size - 1, ...List.filled(i, 0)];
        final prefix = partial.join(',');
        if (!seen.any((key) => key.startsWith('$prefix,'))) attempt(partial);
      }
      final masked = size - (1 << (size.bitLength - 1));
      for (final k in [
        1,
        masked,
        for (final d in [2, 3, 5, 7, 10]) size ~/ d,
        size - 2,
        size - 1,
      ]) {
        if (k > 0) attempt(empty(k));
      }
      final lengths = <int>[];
      for (var k = size ~/ 2; k < size; k = max(k + 1, (size + k) ~/ 2)) {
        lengths.add(k);
        attempt(empty(k));
      }
      for (var i = 1; i < min(8, size); i++) {
        for (final k in lengths) {
          if (i <= k && size - k <= bound) attempt(empty(k)..[i] = size - k);
        }
      }
      for (var i = 1; i < min(4, size); i++) {
        for (final x in [2, 4, 3, 7, 8, bound]) {
          if (x <= bound) attempt(empty(size - 1)..[i] = x);
        }
      }
    }
    void elements(Iterable<int> values, {bool reserve = false}) {
      for (var i = 1; i <= size; i++) {
        for (final value in values) {
          attempt(empty(size)..[i] = value, reserve: reserve);
        }
      }
    }

    final changed = retained.any((x) => x != base);
    for (var sweep = 0; sweep < (changed ? 2 : 1); sweep++) {
      for (final count in {size + 1, maximum}) {
        if (count <= size || count > maximum) continue;
        final child = TestCase._(parent.spawn());
        emit([
          count,
          ...suffix,
          ...List.generate(count - size, (_) => child.integer(0, limit(count))),
        ], 'shrink');
      }
      elements([min(base + 1, bound), bound], reserve: true);
      for (var retry = 0; retry < 6; retry++) {
        for (var delta = 1; delta <= 5; delta++) {
          final k = size + delta;
          if (k <= maximum) {
            if (k != size + 1 && k != maximum && (k != n || changed))
              emit([k, ...suffix], 'shrink');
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
          if (size >= 3 && delta < size) attempt(empty(size - delta));
        }
        elements(Iterable.generate(min(bound - base, 5), (i) => base + i + 1));
      }
    }
    emit([size, ...suffix], 'final');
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

/// Confirm the first qualifying total. Set [shrink] to explore shorter
/// packets when zero also fails or a positive first reading preserves the failure.
/// The first entry in the observed tape is the count, excluded from the sum.
String checkReadingTotal({
  required int maximum,
  required int seed,
  required int cases,
  required int failAt,
  bool shrink = false,
  int? failThrough,
  int multipleOf = 1,
  bool sized = false,
  required void Function(CountedEvent) observe,
}) {
  final upper = failThrough ?? maximum * maximum;
  if (shrink) {
    if (failAt != 0 && (failAt != 1 || multipleOf != 1 || maximum > 10)) {
      throw UnsupportedError('Only zero and unit minima are supported');
    }
    return _reducePacket(
      byTotal: true,
      ignoreBelow: failAt,
      maximum: maximum,
      seed: seed,
      cases: cases,
      minimumExclusive: upper,
      multipleOf: multipleOf,
      sized: sized,
      observe: observe,
    );
  }
  void report(TestCase tc, List<int> tape, bool allowed, String phase) {
    final sum = tape.skip(1).fold<int>(0, (a, b) => a + b);
    final fails = allowed && sum >= failAt && sum <= upper;
    observe((
      tape: tape,
      testCase: tc,
      phase: phase,
      accepted: false,
      verdict: !allowed
          ? 'reject'
          : fails
          ? 'fail'
          : 'pass',
    ));
  }

  late List<int> last;
  final status = _generateCounted(
    _Stream.seeded(seed),
    (_) {},
    maximum: maximum,
    cases: cases,
    multipleOf: multipleOf,
    sized: sized,
    failFrom: failAt,
    failThrough: upper,
    byTotal: true,
    observe: (tc, tape, allowed) {
      last = tape;
      report(tc, tape, allowed, 'generate');
    },
  );
  if (status == 'fail') {
    final limit = sized && last.first > 0 ? maximum ~/ last.first : maximum;
    for (var i = 0; i < 5; i++) {
      final tc = TestCase._(null);
      for (var j = 0; j < last.length; j++) {
        tc._wide(
          BigInt.zero,
          BigInt.from(j == 0 ? maximum : limit),
          BigInt.from(last[j]),
        );
      }
      report(tc, last, true, i == 4 ? 'final' : 'unreported');
    }
  }
  return status;
}
