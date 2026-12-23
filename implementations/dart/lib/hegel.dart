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

// The reference distribution is flat around zero with logarithmic tails.
// Match its density at ±256 so intervals can straddle the join.
abstract final class _Distribution {
  static double outer(double x) {
    final z = log(1 + x.abs()) / ln2 / 13;
    return .5 + x.sign * .5 * z / sqrt(2 + z * z);
  }

  static final right = outer(256);
  static final density =
      .35355339059327423 *
      pow(1 + pow(log(257) / ln2 / 13, 2) / 2, -1.5) /
      (13 * 257 * ln2);
  static final alpha = 1 / (512 * density + 1 - (right - outer(-256)));
  static final beta = alpha * density * 512;
  static final edge = alpha * outer(-256);
  static double cdf(double x) {
    if (x < -256) return alpha * outer(x);
    if (x <= 256) return edge + beta * ((x + 256) / 512);
    return edge + beta + alpha * (outer(x) - right);
  }

  static int sample(int lo, int hi, double u) {
    final a = cdf(lo - .5);
    final x = a + u * (cdf(hi + .5) - a);
    if (x > edge && x < edge + beta)
      return (-256 + 512 * ((x - edge) / beta)).round().clamp(lo, hi);
    final p = x > edge ? right + (x - edge - beta) / alpha : x / alpha;
    final y = 13 * ((2 * p - 1) / sqrt(2 * p * (1 - p)));
    return (y.sign * (exp(y.abs() * ln2) - 1)).round().clamp(lo, hi);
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

  int integer(int lo, int hi) => _integer(lo, hi, null);

  int _integer(int lo, int hi, int? copied) {
    if (lo < -32768 || hi > 32767 || lo > hi || hi - lo >= 256) {
      throw RangeError(
        'Use 1 to 256 consecutive values within -32768 through 32767',
      );
    }
    final s = _stream;
    int v = 0.clamp(lo, hi);
    if (copied != null) {
      if (copied >= lo && copied <= hi) {
        v = copied;
      } else if (v < hi) {
        v++;
      } else if (v > lo) {
        v--;
      }
    } else if (s != null && lo != hi) {
      final pool = <int>{
        -32768,
        32767,
        lo,
        hi,
        for (int i = -8; i <= 8; i++) i,
        for (int x = 16; x <= 8192; x *= 2) ...[-x, 1 - x, x - 1, x],
      }.where((i) => lo <= i && i <= hi).toList()..sort();
      v = s.unit() < min(.5, .01 * pool.length)
          ? pool[s.index(pool.length)]
          : _Distribution.sample(lo, hi, s.unit());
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

/// A fixed tuple of Boolean probabilities. Nested lists preserve grouping.
/// The callback sees the generated tuple and its flat choice tape.
TestCase? checkBooleans(
  List<Object> shape,
  bool Function(List<Object>, TestCase) property, {
  required int seed,
  int cases = 100,
}) => checkProduct(shape, property, seed: seed, cases: cases);

/// Combine probabilities and inclusive (lo, hi) integer bounds in nested lists.
TestCase? checkProduct(
  List<Object> shape,
  bool Function(List<Object>, TestCase) property, {
  required int seed,
  int cases = 100,
}) {
  if (cases < 1) throw RangeError.value(cases);
  final fields = <Object>[];
  final spans = <(String, int, int)>[];
  String layout(Object part) {
    final start = fields.length;
    if (part is num && part >= 0 && part <= 1) {
      fields.add(part.toDouble());
      spans.add(('boolean', start, 1));
      spans.add(('raw', start, 1));
      return 'b';
    }
    if (part is (int, int)) {
      fields.add(part);
      spans.add(('integer', start, 1));
      spans.add(('rawInteger', start, 1));
      return 'i';
    }
    if (part is! List<Object> || part.isEmpty) {
      throw ArgumentError(
        'Expected a probability, integer bounds or a nonempty list',
      );
    }
    final slot = spans.length;
    spans.add(('', start, 0));
    final label = '(${part.map(layout).join()})';
    spans[slot] = (label, start, fields.length - start);
    return label;
  }

  layout(shape);
  final byLabel = <String, List<(int, int)>>{};
  for (final (label, start, length) in spans) {
    (byLabel[label] ??= []).add((start, length));
  }
  final groups = byLabel.values.where((g) => g.length > 1).toList();
  final parent = _Stream.seeded(seed);
  final seen = <String>{};
  var source = <Object>[];
  var attempts = 0;
  for (var i = 0; i < cases; i++) {
    List<Object>? proposal;
    while (attempts > 0) {
      attempts--;
      final group = groups[parent.index(groups.length)];
      final a = parent.index(group.length);
      var b = parent.index(group.length - 1);
      if (b >= a) b++;
      final (left, width) = group[min(a, b)];
      final (right, _) = group[max(a, b)];
      if (fields[left] != fields[right]) continue;
      final donor = parent.word() < 0 ? left : right;
      final candidate = List.of(source);
      candidate.setRange(
        donor == left ? right : left,
        (donor == left ? right : left) + width,
        source,
        donor,
      );
      if (!seen.contains(candidate.join(','))) {
        proposal = candidate;
        break;
      }
    }
    // Even a complete proposal reserves its own child stream.
    final tc = TestCase._(i == 0 && cases > 1 ? null : parent.spawn());
    final values = <Object>[];
    for (final p in fields) {
      if (p is (int, int)) {
        values.add(tc._integer(p.$1, p.$2, proposal?[values.length] as int?));
        continue;
      }
      p as double;
      final forced = p == 0 || p == 1;
      values.add(
        proposal == null || forced
            ? tc.boolean(p)
            : tc._record('boolean', proposal[values.length] as bool, {'p': p}),
      );
    }
    var cursor = 0;
    Object project(Object x) =>
        x is List<Object> ? x.map(project).toList() : values[cursor++];
    if (!property(shape.map(project).toList(), tc)) return tc;
    seen.add(values.join(','));
    if (proposal == null && i >= 9 && groups.isNotEmpty) {
      source = values;
      attempts = 5;
    }
  }
  return null;
}
