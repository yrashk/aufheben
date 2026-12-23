import 'dart:math';

class _Stream {
  final List<int> state;
  _Stream(this.state);
  factory _Stream.seeded(int seed) {
    return _Stream(
      List.generate(4, (_) {
        seed += 0x9e3779b97f4a7c15;
        var z = seed;
        z = (z ^ (z >>> 30)) * 0xbf58476d1ce4e5b9;
        z = (z ^ (z >>> 27)) * 0x94d049bb133111eb;
        return z ^ (z >>> 31);
      }),
    );
  }

  int word() {
    final [a, b, c, d] = state;
    final t = a + d;
    final u = d ^ b;
    state[0] = a ^ u;
    state[1] = b ^ c ^ a;
    state[2] = c ^ a ^ (b << 17);
    state[3] = (u << 45) | (u >>> 19);
    return a + ((t << 23) | (t >>> 41));
  }

  double unit() => (word() >>> 11) / 9007199254740992;
  int index(int n) {
    final p = (word() >>> 32) * n;
    final low = p & 0xffffffff;
    if (low > 0x100000000 - n) {
      return (p >>> 32) + ((low + (((word() >>> 32) * n) >>> 32)) >>> 32);
    }
    return p >>> 32;
  }

  double gamma(double a) {
    if (a < 1) return gamma(a + 1) * pow(unit(), 1 / a);
    final d = a - 1 / 3, c = 1 / sqrt(9 * d);
    while (true) {
      final x = sqrt(-2 * log(1 - unit())) * cos(2 * pi * unit());
      final t = 1 + c * x;
      if (t <= 0) continue;
      final v = t * t * t, u = unit();
      if (u < 1 - 0.0331 * x * x * x * x ||
          log(u) < 0.5 * x * x + d * (1 - v + log(v)))
        return d * v;
    }
  }

  _Stream spawn() {
    final child = _Stream(List.generate(4, (_) => word()));
    for (final a in const <double>[
      .08,
      .8,
      .12,
      2.2,
      .25,
      .25,
      .25,
      .25,
      .25,
      .25,
      .25,
      .25,
      .25,
      .125,
      .125,
      .125,
      .125,
      .125,
      .25,
      .25,
      4,
    ]) {
      child.gamma(a);
    }
    return child;
  }
}

class TestCase {
  final _Stream? _stream;
  final choices = <Map<String, dynamic>>[];
  TestCase._(this._stream);

  T _record<T>(
    String kind,
    T value,
    Map<String, dynamic> constraints, {
    bool forced = false,
  }) {
    choices.add({
      'type': kind,
      'value': value,
      'was_forced': forced,
      'constraints': constraints,
    });
    return value;
  }

  /// Endpoints are forced. Every other probability consumes one word,
  /// even when its integer threshold truncates to zero.
  bool boolean([double probability = 0.5]) {
    if (!(probability >= 0 && probability <= 1)) {
      throw ArgumentError.value(probability, 'probability');
    }
    final forced = probability == 0 || probability == 1;
    bool value = probability == 1;
    final stream = _stream;
    if (!forced && stream != null) {
      final word = stream.word();
      // Native Dart integers are signed. Remove the high bit from both
      // operands before comparing a threshold in the upper half.
      const scale = 18446744073709551616.0;
      if (probability < 0.5) {
        value = word >= 0 && word < (probability * scale).toInt();
      } else {
        value =
            word >= 0 ||
            (word & 0x7fffffffffffffff) < ((probability - 0.5) * scale).toInt();
      }
    }
    return _record('boolean', value, {'p': probability}, forced: forced);
  }

  int integer(int lo, int hi) {
    if (lo < -255 || hi > 255 || lo > hi || hi - lo >= 256) {
      throw RangeError(
        'Use 1 to 256 consecutive values within -255 through 255',
      );
    }
    final s = _stream;
    int v = 0.clamp(lo, hi);
    if (s != null && lo != hi) {
      final pool = <int>{
        lo,
        hi,
        for (int i = -8; i <= 8; i++) i,
        for (int x = 16; x <= 256; x *= 2) ...[-x, 1 - x, x - 1, x],
      }.where((i) => lo <= i && i <= hi).toList()..sort();
      v = s.unit() < min(.5, .01 * pool.length)
          ? pool[s.index(pool.length)]
          : (lo - .5 + s.unit() * (hi - lo + 1)).round().clamp(lo, hi);
    }
    return _record('integer', v, {
      'min_value': lo,
      'max_value': hi,
      'weights': null,
      'shrink_towards': 0,
    });
  }
}

/// Return the first counterexample, or null if every callback succeeds.
TestCase? check(
  bool Function(TestCase) property, {
  required int seed,
  int cases = 100,
}) {
  if (cases < 1) throw RangeError.value(cases);
  final parent = _Stream.seeded(seed);
  for (int i = 0; i < cases; i++) {
    final tc = TestCase._(i == 0 && cases > 1 ? null : parent.spawn());
    if (!property(tc)) return tc;
  }
  return null;
}
