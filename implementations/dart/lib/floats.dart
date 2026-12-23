part of 'hegel.dart';

int _bits(double x, [bool narrow = false]) => narrow
    ? (ByteData(4)..setFloat32(0, x)).getUint32(0)
    : (ByteData(8)..setFloat64(0, x)).getInt64(0);
double _real(int x, [bool narrow = false]) => narrow
    ? (ByteData(4)..setUint32(0, x)).getFloat32(0)
    : (ByteData(8)..setInt64(0, x)).getFloat64(0);

/// Draw at binary64 precision. Only the public result is narrowed.
extension FloatDraw on TestCase {
  double floating({
    int width = 64,
    double low = double.negativeInfinity,
    double high = double.infinity,
    bool excludeLow = false,
    bool excludeHigh = false,
  }) {
    final d = _FloatDomain(width, low, high, excludeLow, excludeHigh);
    final s = _stream;
    final raw = s == null ? d.simplest() : d.sample(s);
    return _recordFloat(d, raw);
  }

  double _recordFloat(_FloatDomain d, double raw) {
    Object wire(double x) => !x.isFinite || x == 0 && x.isNegative
        ? ['float', BigInt.from(_bits(x)).toUnsigned(64)]
        : x;
    _record('float', wire(raw), {
      'min_value': wire(d.lo),
      'max_value': wire(d.hi),
      'allow_nan': d.nan,
      'allow_infinity': d.inf,
      'smallest_nonzero_magnitude': d.minimum,
    });
    return d.project(raw);
  }
}

/// Replay one binary64 choice, checking the domain before projecting to width.
(double, TestCase) replayFloat(
  double raw, {
  int width = 64,
  double low = double.negativeInfinity,
  double high = double.infinity,
  bool excludeLow = false,
  bool excludeHigh = false,
}) {
  final domain = _FloatDomain(width, low, high, excludeLow, excludeHigh);
  if (!domain.valid(raw)) throw ArgumentError('Float outside replay domain');
  final tc = TestCase._(null);
  return (tc._recordFloat(domain, raw), tc);
}

class _FloatDomain {
  static const mask = (1 << 52) - 1;
  final bool narrow;
  final int e, m;
  final double largest;
  late final double tiny, normal, minimum, lo, hi;
  late final bool nan, inf;

  _FloatDomain(int width, double a, double b, bool openA, bool openB)
    : narrow = width == 32,
      e = width == 32 ? 127 : 1023,
      m = width == 32 ? 23 : 52,
      largest = width == 32 ? _real(0x7f7fffff, true) : double.maxFinite {
    if ((width != 32 && width != 64) ||
        (openA && a == double.infinity) ||
        (openB && b == double.negativeInfinity) ||
        a.isNaN ||
        b.isNaN ||
        narrow &&
            (_real(_bits(a, true), true) != a ||
                _real(_bits(b, true), true) != b))
      throw ArgumentError('Invalid float bounds or width');
    normal = pow(2.0, 1 - e).toDouble();
    tiny = pow(2.0, 1 - e - m).toDouble();
    lo = openA ? next(a) : a;
    hi = openB ? -next(-b) : b;
    if (lo.compareTo(hi) > 0) throw ArgumentError('Empty float range');
    minimum = lo < normal && hi > -normal ? tiny : normal;
    nan = lo == double.negativeInfinity && hi == double.infinity;
    inf = lo == double.negativeInfinity || hi == double.infinity;
  }

  double next(double x, {bool pool = false}) {
    if (pool && !narrow && x == 0 && x.isNegative) return 0.0;
    if (x == double.infinity) return x;
    if (x == 0) return tiny;
    return _real(_bits(x, narrow) + (x < 0 ? -1 : 1), narrow);
  }

  double simplest() {
    double positive(double a, double b) {
      if (a.ceilToDouble() <= b) return a.ceilToDouble();
      var h = _bits(b);
      while (h & mask != 0 && h & (h - 1) >= _bits(a)) {
        h &= h - 1;
      }
      return _real(h);
    }

    if (lo > 0) return positive(max(lo, minimum), hi);
    if (hi < 0) return -positive(max(-hi, minimum), -lo);
    return hi == 0 ? hi : 0.0;
  }

  bool valid(double x) => x.isNaN
      ? nan
      : x.compareTo(lo) >= 0 &&
            x.compareTo(hi) <= 0 &&
            (x == 0 || x.abs() >= minimum);

  double project(double x) {
    if (!narrow || !x.isFinite) return x;
    final y = _real(_bits(x, true), true);
    if (y.isFinite) return y;
    final a = max(lo, -largest), b = min(hi, largest);
    return _real(_bits(a + (b - a) * ((_bits(x) & mask) / mask), true), true);
  }

  double sample(_Stream s) {
    bool flip() => s.word() < 0;
    int between(int a, int b) {
      final n = BigInt.from(b - a + 1);
      BigInt product() => BigInt.from(s.word()).toUnsigned(64) * n;
      final p = product(), r = p.toUnsigned(64);
      final carry = r > (BigInt.one << 64) - n
          ? (r + (product() >> 64)) >> 64
          : BigInt.zero;
      return a + ((p >> 64) + carry).toInt();
    }

    double? pick(List<double> xs) {
      final pool = xs.where(valid).map((v) => _bits(v)).toSet().toList();
      return pool.isEmpty ? null : _real(pool[s.index(pool.length)]);
    }

    double? band(double a, double b) {
      if (a > b) return null;
      final l = _bits(a), h = _bits(b), base = between(l >> 52, h >> 52) << 52;
      return _real(between(max(l, base), min(h, base + mask)));
    }

    double? magnitude(int i, double a, double b) {
      if (i == 1) return band(max(a, normal), min(b, _real(_bits(.1) - 1)));
      if (i == 2) return band(max(a, tiny), min(b, normal - tiny));
      if (i == 3 || i == 14) {
        final l = _bits(a, narrow), h = _bits(min(b, largest), narrow);
        if (i == 3) {
          final one = _bits(1, narrow),
              span = 1 << (m - 1 - s.index(m)),
              first = flip();
          for (final below in [first, !first]) {
            final x = max(l, below ? one - 2 * span + 1 : one),
                y = min(h, below ? one - 1 : one + span - 1);
            if (x <= y) return _real(between(x, y), narrow);
          }
        } else {
          final first = max(1, (l + (1 << m) - 1) >> m), last = h >> m;
          if (first <= last) {
            final v = between(first, last) << m;
            return _real(flip() && v > l ? v - 1 : v, narrow);
          }
        }
        return null;
      }
      if (i == 4 || i == 5) {
        final half = i == 5, shift = half ? 0.5 : 0.0;
        final l = max(half ? 0 : 1, (a - shift).ceil()),
            h = min(half ? (1 << m) - 1 : 1 << (m + 1), (b - shift).floor());
        if (l > h) return null;
        final k = l.bitLength + s.index(h.bitLength - l.bitLength + 1),
            limit = 1 << k;
        return between(max(l, limit >> 1), min(h, limit - 1)) + shift;
      }
      double power(int k) => pow(2.0, k).toDouble();
      if (i == 6) return band(max(a, power(e)), min(b, largest));
      if (i == 7 || i == 8) {
        final k = i == 7 ? (1 + e) ~/ 2 : (1 - e) ~/ 2;
        return band(
          max(a, power(k - (i == 7 ? 1 : 2))),
          min(b, _real(_bits(power(k + 1)) - 1)),
        );
      }
      return band(a, b);
    }

    double? signed(int i) {
      final first = flip();
      for (final neg in [first, !first]) {
        final a = max(minimum, neg ? -hi : lo),
            b = min(double.maxFinite, neg ? -lo : hi);
        if (a <= b) {
          final v = magnitude(i, a, b);
          if (v != null) return neg ? -v : v;
        }
      }
      return null;
    }

    double? category(int i) {
      switch (i) {
        case 0:
          return pick([
            lo,
            hi,
            next(lo, pool: true),
            lo + 1,
            hi - 1,
            -next(-hi, pool: true),
          ]);
        case 9:
          if (!nan) return null;
          final sign = flip() ? 1 << 63 : 0,
              payload = flip() ? 1 << 51 : between(1, mask);
          return _real(sign | 0x7ff0000000000000 | payload);
        case 10:
          return pick([double.infinity, double.negativeInfinity]);
        case 11:
          return pick([largest, -largest]);
        case 12:
          final limit = (1 << (m + 1)).toDouble();
          return pick([limit, -limit]);
        case 13:
          return pick([0.0, -0.0]);
        case 15:
          final decimal = flip(),
              q = decimal
                  ? pow(10, 1 + s.index(8)).toInt()
                  : 2 * between(1, 500) + 1;
          var n = between(1, decimal ? 100 * q : 300);
          if (n % (decimal ? 5 : q) == 0) n++;
          final x = (flip() ? -n : n) / q;
          if (valid(x)) return x;
          if (valid(-x)) return -x;
          if ((hi - lo).isFinite) {
            final d = 2 * between(1, 500) + 1;
            return lo + (hi - lo) * (between(1, d - 1) / d);
          }
          return null;
        case 16:
          return null;
        default:
          return signed(i);
      }
    }

    final u = s.unit();
    var sum = 0.0;
    for (var i = 0; i < s.floatWeights.length; i++) {
      sum += s.floatWeights[i];
      if (u < sum) {
        final v = category(i);
        if (v != null && valid(v)) return v;
        break;
      }
    }
    if (flip()) {
      final v = signed(16);
      if (v != null) return v;
    }
    final t = s.unit(),
        x =
            max(lo, -double.maxFinite) * (1 - t) +
            min(hi, double.maxFinite) * t;
    return valid(x) ? x : simplest();
  }
}
