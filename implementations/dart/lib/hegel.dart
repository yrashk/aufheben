import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:math';
import 'dart:typed_data';

part 'floats.dart';
part 'counted.dart';
part 'replay.dart';
part 'short_recording.dart';

class _Stream {
  final List<int> state;
  _Stream(this.state);
  late final List<double> weights, floatWeights;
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
    final params = <double>[];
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
      params.add(child.gamma(a));
    }
    final total = params.take(4).reduce((a, b) => a + b);
    child.weights = params.take(3).map((x) => x / total).toList();
    final floatTotal = params.skip(4).reduce((a, b) => a + b);
    child.floatWeights = params.skip(4).map((v) => v / floatTotal).toList();
    return child;
  }
}

// The reference distribution is flat around zero with logarithmic tails.
// Match its density at ±256 so intervals can straddle the join.
abstract final class _Distribution {
  static double outer(double x) {
    final magnitude = 1 + x.abs();
    final exponent = BigInt.from(magnitude).bitLength - 1;
    final z = (exponent + log(magnitude / pow(2.0, exponent)) / ln2) / 13;
    return .5 + x.sign * .5 * z / sqrt(2 + z * z);
  }

  static final right = outer(256);
  static final density =
      .35355339059327423 *
      pow(1 + pow(log(257) / ln2 / 13, 2) / 2, -1.5) /
      (13 * 257 * ln2);
  static final alpha = 1 / (512 * density + (1 - (right - outer(-256))));
  static final beta = alpha * density * 512;
  static final edge = alpha * outer(-256);
  static double cdf(double x) {
    if (x < -256) return alpha * outer(x);
    if (x <= 256) return edge + beta * ((x + 256) / 512);
    return edge + beta + alpha * (outer(x) - right);
  }

  // SunPro expm1 reduction for positive quantiles. See LICENSE.expm1.
  static double expMinusOne(double v) {
    final k = (v * 1.4426950408889634).round();
    final hi = v - k * .6931471803691238, lo = k * 1.9082149292705877e-10;
    final x = hi - lo, c = hi - x - lo, h = .5 * x * x;
    final poly =
        1 +
        h *
            (-.03333333333333313 +
                h *
                    (.0015873015872548146 +
                        h *
                            (-7.936507578674879e-5 +
                                h *
                                    (4.008217827329362e-6 +
                                        h * (-2.0109921818362437e-7)))));
    final t = 3 - poly * .5 * x,
        e = x * (h * ((poly - t) / (6 - x * t)) - c) - c - h;
    final scale = pow(2.0, k).toDouble();
    if (k > 56) return (x - e + 1) * scale - 1;
    if (k < 20) return (x - e + (1 - 1 / scale)) * scale;
    return (x - (e + 1 / scale) + 1) * scale;
  }

  static BigInt continuous(BigInt lo, BigInt hi, _Stream s) {
    final a = cdf(lo.toDouble() - .5), b = cdf(hi.toDouble() + .5);
    if (b - a < 1e-13) {
      BigInt next() =>
          BigInt.from(s.word()).toUnsigned(64) |
          (BigInt.from(s.word()).toUnsigned(64) << 64);
      final size = hi - lo + BigInt.one,
          product = next() * size,
          residue = product.toUnsigned(128);
      final carry = residue > (BigInt.one << 128) - size
          ? (residue + ((next() * size) >> 128)) >> 128
          : BigInt.zero;
      return lo + (product >> 128) + carry;
    }
    final rounded = quantile(a + s.unit() * (b - a));
    return rounded < lo
        ? lo
        : rounded > hi
        ? hi
        : rounded;
  }

  static BigInt quantile(double x) {
    double v;
    if (x > edge && x < edge + beta) {
      v = -256 + 512 * ((x - edge) / beta);
    } else {
      final p = x > edge ? right + (x - edge - beta) / alpha : x / alpha;
      final y = 13 * ((2 * p - 1) / sqrt(2 * p * (1 - p)));
      v = y.sign * expMinusOne(y.abs() * ln2);
    }
    return BigInt.from(v.roundToDouble());
  }

  // Outside signed 128-bit bounds the inverse distribution chooses a
  // bit length. The low bits then come from an inclusive uniform draw.
  static BigInt magnitude(BigInt span, _Stream s) {
    final a = cdf(-.5);
    final b = cdf(min(span.toDouble(), double.maxFinite) + .5);
    final width = min(
      span.bitLength,
      quantile(a + s.unit() * (b - a)).bitLength,
    );
    if (width == 0) return BigInt.zero;
    final floor = BigInt.one << (width - 1);
    final room = width == span.bitLength ? span - floor : floor - BigInt.one;
    final bits = room.bitLength;
    while (true) {
      var offset = BigInt.zero;
      for (var i = 0; i < bits; i += 8) {
        offset |= BigInt.from((s.word() >>> 32) & 255) << i;
      }
      offset = offset.toUnsigned(bits);
      if (offset <= room) return floor + offset;
    }
  }

  static final landmarks = <BigInt>{
    for (int i = -8; i <= 8; i++) BigInt.from(i),
    for (int i = 4; i <= 13; i++)
      for (final x in [BigInt.one << i]) ...[
        -x,
        BigInt.one - x,
        x - BigInt.one,
        x,
      ],
    for (int i in [15, 31, 63]) ...[
      -(BigInt.one << i),
      (BigInt.one << i) - BigInt.one,
    ],
  }.toList()..sort();

  static List<BigInt> buildDiffuse() {
    final bases = {
      for (int i = 16; i <= 65; i++) BigInt.one << i,
      for (int i = 5; i <= 19; i++) BigInt.from(10).pow(i),
      ...[
        '510510',
        '6469693230',
        '304250263527210',
        '32589158477190044730',
      ].map(BigInt.parse),
    };
    var factorial = BigInt.one;
    for (int i = 1; i <= 20; i++) {
      factorial *= BigInt.from(i);
      if (i >= 9) bases.add(factorial);
    }
    return {
      for (final b in bases)
        for (final d in [b - BigInt.one, b, b + BigInt.one]) ...[d, -d],
    }.toList()..sort();
  }

  static final diffuse = buildDiffuse();

  static BigInt sample(BigInt lo, BigInt hi, _Stream s) {
    final u = s.unit(), w = s.weights;
    bool inside(BigInt n) => n >= lo && n <= hi;
    BigInt pick(List<BigInt> values) => values[s.index(values.length)];
    if (lo < -(BigInt.one << 127) || hi >= BigInt.one << 127) {
      if (u < w[0])
        return pick({lo, hi, lo + BigInt.one, hi - BigInt.one}.toList());
      if (u < w[0] + w[1]) {
        final pool = landmarks.where(inside).toList();
        if (pool.isNotEmpty) return pick(pool);
      }
      if (u < w[0] + w[1] + w[2]) {
        final limit = min(128, (hi - lo).bitLength);
        final powers = [
          for (int i = limit; i > 0; i--) -(BigInt.one << i),
          for (int i = 1; i <= limit; i++) BigInt.one << i,
        ].where(inside).toList();
        if (powers.isNotEmpty) return pick(powers);
      }
      final center = lo > BigInt.zero
          ? lo
          : hi < BigInt.zero
          ? hi
          : BigInt.zero;
      final below = center - lo, above = hi - center;
      final n = magnitude(below > above ? below : above, s);
      return n <= below && (n > above || s.word() < 0)
          ? center - n
          : center + n;
    }
    if (hi - lo < BigInt.from(256)) {
      final pool = {
        lo,
        hi,
        ...landmarks.where(inside),
        ...diffuse.where(inside),
      }.toList()..sort();
      if (u < min(.5, .01 * pool.length)) return pick(pool);
    } else {
      if (u < w[0]) return pick([lo, hi, lo + BigInt.one, hi - BigInt.one]);
      if (u < w[0] + w[1]) {
        final pool = landmarks.where(inside).toList();
        if (pool.isNotEmpty) return pick(pool);
      }
      if (u < w[0] + w[1] + w[2]) {
        final pool = diffuse.where(inside).toList();
        if (pool.isNotEmpty) return pick(pool);
      }
    }
    return continuous(lo, hi, s);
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

  int integer(int lo, int hi) =>
      bigInteger(BigInt.from(lo), BigInt.from(hi)).toInt();

  BigInt bigInteger(BigInt lo, BigInt hi) => _wide(lo, hi, null);

  BigInt _wide(BigInt lo, BigInt hi, BigInt? copied) {
    if (lo > hi) {
      throw ArgumentError('Expected ordered integer bounds');
    }
    final s = _stream;
    var v = lo.isNegative ? (hi.isNegative ? hi : BigInt.zero) : lo;
    if (copied != null) {
      if (copied >= lo && copied <= hi) {
        v = copied;
      } else if (v < hi) {
        v += BigInt.one;
      } else if (v > lo) {
        v -= BigInt.one;
      }
    } else if (s != null && lo != hi) {
      v = _Distribution.sample(lo, hi, s);
    }
    return _record('integer', v, {
      'min_value': lo,
      'max_value': hi,
      'weights': null,
      'shrink_towards': 0,
    });
  }

  BigInt _bits(int bits) =>
      bigInteger(BigInt.zero, (BigInt.one << bits) - BigInt.one);
  BigInt _words() => (_bits(64) << 64) | _bits(64);
  String _hex(BigInt bits) => bits.toRadixString(16).padLeft(32, '0');

  /// The result has no separators. The choices retain the unmasked words.
  String uuid({int version = 0, bool allowNil = false}) {
    if (version < 0 || version > 5 || (version != 0 && allowNil))
      throw ArgumentError('Invalid UUID settings');
    if (allowNil && boolean(.1)) return _hex(BigInt.zero);
    var raw = _words();
    if (version == 0) return _hex(raw == BigInt.zero ? BigInt.one : raw);
    raw &= ~((BigInt.from(15) << 76) | (BigInt.from(3) << 62));
    return _hex(raw | (BigInt.from(version) << 76) | (BigInt.two << 62));
  }

  String ipv4({int? base, int? prefix}) {
    int x;
    if (base != null || prefix != null) {
      if (base == null ||
          prefix == null ||
          prefix < 0 ||
          prefix > 32 ||
          base < 0 ||
          base > 0xffffffff ||
          base % (1 << (32 - prefix)) != 0)
        throw ArgumentError('Expected an aligned network');
      x = integer(base, base + (1 << (32 - prefix)) - 1);
    } else if (integer(0, 1) == 0) {
      x = 0;
      for (var i = 0; i < 4; i++) {
        x = x * 256 + integer(0, 255);
      }
    } else {
      final (start, bits) = _v4[integer(0, _v4.length - 1)];
      x = start + _bits(bits).toInt();
    }
    return [for (int i = 24; i >= 0; i -= 8) (x >> i) & 255].join('.');
  }

  String ipv6({bool mixed = false}) {
    if (mixed && integer(0, 1) == 0) return ipv4();
    if (integer(0, 1) == 0) return _hex(_words());
    final (start, bits) = _v6[integer(0, _v6.length - 1)];
    return _hex(BigInt.parse(start, radix: 16) + _bits(bits));
  }
}

String? _rejectionLimit(int valid, int rejected, bool suppressFilter) {
  if (!suppressFilter && valid < 10 && rejected >= 50) return 'filter_too_much';
  if (rejected > 458 + 100 * valid) return valid == 0 ? 'unsatisfiable' : 'pass';
  return null;
}

/// Return null from the callback to reject a trial, false for a failure.
/// A pass can be partial when rejections exhaust the search allowance.
({String status, int passed, int rejected, TestCase? failure}) checkFiltered(
  bool? Function(TestCase) property, {
  required int seed,
  int cases = 100,
  bool suppressFilter = false,
}) {
  if (cases < 1) throw RangeError.value(cases);
  final parent = _Stream.seeded(seed);
  var passed = 0, rejected = 0;
  while (passed < cases) {
    final first = passed + rejected == 0;
    final tc = TestCase._(first && cases > 1 ? null : parent.spawn());
    final verdict = property(tc);
    if (verdict == null) {
      final status = _rejectionLimit(passed, ++rejected, suppressFilter);
      if (status != null) {
        return (status: status, passed: passed, rejected: rejected, failure: null);
      }
    } else if (!verdict) {
      return (status: 'fail', passed: passed, rejected: rejected, failure: tc);
    } else {
      passed++;
    }
  }
  return (status: 'pass', passed: passed, rejected: rejected, failure: null);
}

/// Return the first counterexample, or null if every callback succeeds.
TestCase? check(
  bool Function(TestCase) property, {
  required int seed,
  int cases = 100,
}) {
  return checkFiltered(property, seed: seed, cases: cases).failure;
}

/// A fixed tuple of Boolean probabilities. Nested lists preserve grouping.
/// The callback sees the generated tuple and its flat choice tape.
TestCase? checkBooleans(
  List<Object> shape,
  bool Function(List<Object>, TestCase) property, {
  required int seed,
  int cases = 100,
}) => checkProduct(shape, property, seed: seed, cases: cases);

/// Use the previous two raw BigInt choices as inclusive bounds, in either order.
class BetweenPrevious {
  const BetweenPrevious();

  (BigInt, BigInt) bounds(List<Object> values, int index) {
    final a = values[index - 2] as BigInt;
    final b = values[index - 1] as BigInt;
    return a <= b ? (a, b) : (b, a);
  }
}

/// Draw from [bounds] and apply [map] to the chosen integer.
/// A copy transfers the raw choice. The destination runs its own map.
class MappedInteger {
  final (BigInt, BigInt) bounds;
  final BigInt Function(BigInt) map;

  const MappedInteger(this.bounds, this.map);
}

/// Combine probabilities, inclusive integer bounds and mapped fields in nested lists.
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
    if (part is MappedInteger) {
      spans.add(('mapped', start, 1));
      layout(part.bounds);
      return 'm';
    }
    if (part is BetweenPrevious &&
        (start < 2 ||
            fields
                .skip(start - 2)
                .any((x) => x is! (BigInt, BigInt) && x is! BetweenPrevious))) {
      throw ArgumentError(
        'BetweenPrevious requires two preceding BigInt fields',
      );
    }
    if (part is (int, int) ||
        part is (BigInt, BigInt) ||
        part is BetweenPrevious) {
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
      // Compare the original domains before copying. The recipient's
      // bounds can change again as we consume the proposed tape.
      Object domain(int i) {
        final field = fields[i];
        if (field is (int, int)) {
          return (BigInt.from(field.$1), BigInt.from(field.$2));
        }
        return field is BetweenPrevious ? field.bounds(source, i) : field;
      }

      if (domain(left) != domain(right)) continue;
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
    for (final field in fields) {
      final p = field is BetweenPrevious
          ? field.bounds(values, values.length)
          : field;
      if (p is (int, int)) {
        final copy = proposal?[values.length];
        values.add(
          tc
              ._wide(
                BigInt.from(p.$1),
                BigInt.from(p.$2),
                copy == null ? null : BigInt.parse(copy.toString()),
              )
              .toInt(),
        );
        continue;
      }
      if (p is (BigInt, BigInt)) {
        final copy = proposal?[values.length];
        values.add(
          tc._wide(
            p.$1,
            p.$2,
            copy == null ? null : BigInt.parse(copy.toString()),
          ),
        );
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
    Object project(Object x) {
      if (x is List<Object>) return x.map(project).toList();
      final value = values[cursor++];
      return x is MappedInteger ? x.map(value as BigInt) : value;
    }

    if (!property(shape.map(project).toList(), tc)) return tc;
    seen.add(values.join(','));
    if (proposal == null && i >= 9 && groups.isNotEmpty) {
      source = values;
      attempts = 5;
    }
  }
  return null;
}

// Network order from Hegel special.rs (LICENSE.hegel).
const _v4 = [
  (0x00000000, 24),
  (0x0a000000, 24),
  (0x64400000, 22),
  (0x7f000000, 24),
  (0xa9fe0000, 16),
  (0xac100000, 20),
  (0xc0000000, 8),
  (0xc0000000, 3),
  (0xc0000008, 0),
  (0xc0000009, 0),
  (0xc000000a, 0),
  (0xc00000aa, 0),
  (0xc00000ab, 0),
  (0xc0000200, 8),
  (0xc01fc400, 8),
  (0xc034c100, 8),
  (0xc0586300, 8),
  (0xc0a80000, 16),
  (0xc0af3000, 8),
  (0xc6120000, 17),
  (0xc6336400, 8),
  (0xcb007100, 8),
  (0xf0000000, 28),
  (0xffffffff, 0),
];
const _v6 = [
  ('00000000000000000000000000000001', 0),
  ('00000000000000000000000000000000', 0),
  ('00000000000000000000ffff00000000', 32),
  ('0064ff9b000000000000000000000000', 32),
  ('0064ff9b000100000000000000000000', 80),
  ('01000000000000000000000000000000', 64),
  ('20010000000000000000000000000000', 105),
  ('20010000000000000000000000000000', 96),
  ('20010001000000000000000000000001', 0),
  ('20010001000000000000000000000002', 0),
  ('20010002000000000000000000000000', 80),
  ('20010003000000000000000000000000', 96),
  ('20010004011200000000000000000000', 80),
  ('20010010000000000000000000000000', 100),
  ('20010020000000000000000000000000', 100),
  ('20010db8000000000000000000000000', 96),
  ('20020000000000000000000000000000', 112),
  ('2620004f800000000000000000000000', 80),
  ('fc000000000000000000000000000000', 121),
  ('fe800000000000000000000000000000', 118),
];

/// Generate a count followed by that many readings. Only accepted counts
/// spend the budget. The observer sees every attempt, including rejections.
String generateCounted(
  void Function(List<int>) accept, {
  required int maximum,
  required int seed,
  required int cases,
  int multipleOf = 1,
  bool sized = false,
  void Function(TestCase, List<int>, bool)? observe,
}) {
  return _generateCounted(
    _Stream.seeded(seed),
    accept,
    maximum: maximum,
    cases: cases,
    multipleOf: multipleOf,
    sized: sized,
    observe: observe,
  );
}

String _generateCounted(
  _Stream parent,
  void Function(List<int>) accept, {
  required int maximum,
  required int cases,
  required int multipleOf,
  required bool sized,
  int? failThrough,
  int failFrom = 0,
  bool byTotal = false,
  void Function(TestCase, List<int>, bool)? observe,
}) {
  if (maximum < 0 || maximum > 65 || cases < 1 || multipleOf <= 0) {
    throw ArgumentError(
      'Expected a maximum in 0..65 and positive budget and divisor',
    );
  }
  final seen = <String>{};
  var source = <int>[];
  var attempts = 0, valid = 0, rejected = 0;
  while (valid < cases) {
    List<int>? proposal;
    while (attempts > 0) {
      attempts--;
      parent.index(2); // Generator and primitive spans have the same slots.
      final a = parent.index(source.length);
      var b = parent.index(source.length - 1);
      if (b >= a) b++;
      final left = min(a, b), right = max(a, b);
      if (sized && left == 0 && source.first > 1) continue;
      final donor = parent.word() < 0 ? left : right;
      final copy = List.of(source);
      copy[donor == left ? right : left] = source[donor];
      if (!seen.contains(copy.join(','))) {
        proposal = copy;
        break;
      }
    }
    final tc = TestCase._(seen.isEmpty && cases > 1 ? null : parent.spawn());
    final tape = <int>[];
    int next(int hi) {
      final i = tape.length;
      final copy = proposal != null && i < proposal.length
          ? BigInt.from(proposal[i])
          : null;
      final x = tc._wide(BigInt.zero, BigInt.from(hi), copy).toInt();
      tape.add(x);
      return x;
    }

    final n = next(maximum);
    final limit = sized && n > 0 ? maximum ~/ n : maximum;
    final values = List.generate(n, (_) => next(limit));
    seen.add(tape.join(','));
    final value = byTotal ? values.fold<int>(0, (sum, x) => sum + x) : n;
    final passed = value % multipleOf == 0;
    observe?.call(tc, List.unmodifiable(tape), passed);
    if (passed) {
      if (failThrough != null && value >= failFrom && value <= failThrough)
        return 'fail';
      accept(values);
      valid++;
      if (proposal == null && valid >= 10 && n > 0) {
        source = tape;
        attempts = 5;
      }
    } else {
      final stop = _rejectionLimit(valid, ++rejected, false);
      if (stop != null) return stop;
    }
  }
  return 'pass';
}
