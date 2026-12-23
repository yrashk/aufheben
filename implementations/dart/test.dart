import 'offsets.dart' show offsets;
import 'worker.dart' show run;
import 'lib/hegel.dart';

void main() {
  final low = BigInt.from(-200);
  final high = BigInt.from(200);
  final quantities = [BigInt.from(-129), BigInt.one << 160];
  final recording = integerRecording(quantities);
  final (prefix, _) = replayInteger(recording, low, high);
  final (values, tc) = replayIntegers(recording, [
    (low, high),
    (high, quantities.last),
  ]);
  if (prefix != quantities.first ||
      values.last != quantities.last ||
      tc.choices.length != 2 ||
      integerRecording(values) != recording) {
    throw StateError('Incorrect raw quantities or consumed prefix');
  }
  try {
    replayIntegers(recording, [(low, high), (low, high)]);
    throw StateError('Second choice violated its new bounds');
  } on ArgumentError {
    // Replay cannot replace an invalid choice with a nearby integer.
  }
  final (first, _) = replayInteger(
    'AXicY2QAAi4mIFH/HwACZwGMeJxjZAACLkYQCQAAVwAN',
    low,
    high,
  );
  if (first != BigInt.from(-129)) throw StateError('expected first stream');
  for (final damaged in [
    'AXicY2QAAi4mIFH/HwACZwE=',
    'AXicY2QAAi4mIFH/HwACZwGN',
  ]) {
    try {
      replayInteger(damaged, low, high);
      throw StateError('accepted incomplete or incorrect checksum');
    } on FormatException {
      // No callback can consume this recording.
    }
  }
  final affine = run({
    'op': 'replay',
    'program': {
      'kind': 'affine',
      'lo': 0,
      'hi': 128,
      'scale': -2,
      'offset': 1,
      'fail_at': -255,
    },
    'blob': 'AAEAAAAACgIAAACAAA==',
  });
  if (affine['event']['draws'].single != BigInt.from(-255) ||
      affine['event']['choice_nodes'].single['value'] != BigInt.from(128) ||
      affine['blob'] != 'AAEAAAAACgIAAACAAA==')
    throw StateError('affine replay');
  final (zero, _) = replayInteger(
    'AAIAAAAACgEAAAAABQAAAAA=',
    BigInt.zero,
    BigInt.zero,
  );
  if (zero != BigInt.zero) throw StateError('unused clone');
  try {
    replayInteger('AAIAAAAACgEAAAAABQAAAA==', BigInt.zero, BigInt.zero);
    throw StateError('truncated clone');
  } on FormatException {
    // Unused declared records must still be readable.
  }

  for (final entry in {
    -129: 'AAEAAAAACgIAAAB//w==',
    -128: 'AAEAAAAACgEAAACA',
    0: 'AAEAAAAACgEAAAAA',
    127: 'AAEAAAAACgEAAAB/',
    128: 'AAEAAAAACgIAAACAAA==',
  }.entries) {
    final x = BigInt.from(entry.key);
    if (integerBlob(x) != entry.value ||
        replayInteger(entry.value, x, x).$1 != x) {
      throw StateError('sign byte at $x');
    }
  }
  for (final n in [BigInt.one << 4096, -(BigInt.one << 4096)]) {
    final blob = integerBlob(n);
    final (x, tc) = replayInteger(blob, n, n);
    if (x != n || tc.choices.single['value'] != n)
      throw StateError('lost precision');
    try {
      replayInteger(blob, n + BigInt.one, n + BigInt.two);
      throw StateError('out-of-bounds recording accepted');
    } on ArgumentError {
      // The choice is checked before a property can use it.
    }
  }

  for (final bits in [200, 500, 1153]) {
    if (offsets(bits).join(',') != '0,132,105,50,103,254,31,8,64,186,116,162') {
      throw StateError('translated offsets at $bits bits');
    }
  }
  final hour = (BigInt.zero, BigInt.from(23));
  var collapsed = false, reversed = false;
  final missed = checkProduct(
    [hour, hour, const BetweenPrevious()],
    (values, tc) {
      final [a, b, x] = values.cast<BigInt>();
      final (lo, hi) = a <= b ? (a, b) : (b, a);
      collapsed |= a == b;
      reversed |= a > b;
      final bounds = tc.choices.last['constraints'];
      return lo <= x &&
          x <= hi &&
          bounds['min_value'] == lo &&
          bounds['max_value'] == hi;
    },
    seed: 42,
    cases: 32,
  );
  if (!collapsed || !reversed || missed != null)
    throw StateError('dependent bounds');
  try {
    checkProduct([hour, const BetweenPrevious()], (_, _) => true, seed: 1);
    throw StateError('missing endpoint accepted');
  } on ArgumentError {
    // Invalid shapes fail before calling the property.
  }

  final request = {
    'op': 'replay',
    'blob': 'AAEAAAACAAAAAAAAAAA=',
    'program': {'kind': 'float', 'width': 32},
  };
  if (run(request)['blob'] != request['blob'])
    throw StateError('float round trip');
  for (final changed in [
    {'blob': 'AAAAAAA='},
    {'blob': 'AAEAAAACAA=='},
    {
      'program': {'kind': 'float', 'width': 32, 'lo': 0, 'lo_open': true},
    },
  ]) {
    try {
      run({...request, ...changed});
      throw StateError('invalid replay accepted');
    } on FormatException {
      continue;
    } on ArgumentError {
      continue;
    }
  }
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

  final digit = (BigInt.zero, BigInt.from(9));
  final even = MappedInteger(digit, (x) => x * BigInt.two);
  final odd = MappedInteger(digit, (x) => x * BigInt.two + BigInt.one);
  final mappedRows = <String>[];
  checkProduct(
    [even, odd],
    (pair, tc) {
      final digits = tc.choices.map((node) => node['value']).toList();
      mappedRows.add('$digits -> $pair');
      return true;
    },
    seed: 0,
    cases: 12,
  );
  if (mappedRows[9] != '[5, 3] -> [10, 7]' ||
      mappedRows[10] != '[5, 5] -> [10, 11]' ||
      mappedRows[11] != '[2, 1] -> [4, 3]') {
    throw StateError('Expected raw digit copies with destination maps');
  }
  rows.clear();
  checkProduct(
    [(0, 9), odd],
    (pair, tc) {
      rows.add(pair);
      return true;
    },
    seed: 0,
    cases: 11,
  );
  if (rows.last.toString() != '[5, 11]') {
    throw StateError('Equivalent int and BigInt bounds must allow copies');
  }

  final raw = <String>[];
  final ids = <String>[];
  for (final version in [0, 4]) {
    check(
      (tc) {
        final id = tc.uuid(version: version);
        (version == 0 ? raw : ids).add(id);
        if (tc.choices.length != 2 ||
            tc.choices[0]['constraints']['max_value'] !=
                (BigInt.one << 64) - BigInt.one)
          throw StateError('lost word bounds');
        if (ids.length == 11 &&
            (tc.choices[0]['value'] != BigInt.from(2048) ||
                tc.choices[1]['value'] != BigInt.from(31)))
          throw StateError('masked choice');
        return true;
      },
      seed: 1,
      cases: 11,
    );
  }
  if (raw.first != '00000000000000000000000000000001' ||
      ids.first != '00000000000040008000000000000000' ||
      ids.last != '0000000000004800800000000000001f')
    throw StateError('UUID masks');
  final last = (BigInt.one << 64) - BigInt.one;
  final pair = (BigInt.zero, last);
  final tuples = <List<Object>>[];
  checkProduct(
    [pair, pair],
    (row, tc) {
      tuples.add(row);
      return true;
    },
    seed: 1,
    cases: 11,
  );
  if (tuples.last.toString() != '[18402, 18402]')
    throw StateError('missing pair copy');
  check(
    (tc) {
      if (tc.ipv4(base: 0xffffffff, prefix: 32) != '255.255.255.255')
        throw StateError('IPv4 singleton');
      return true;
    },
    seed: 3,
    cases: 12,
  );
  try {
    check((tc) => tc.ipv4(base: 1, prefix: 24).isNotEmpty, seed: 1);
    throw StateError('accepted unaligned prefix');
  } on ArgumentError {
    /* expected */
  }

  final tail = <int>[];
  check(
    (tc) {
      tail.add(tc.integer(-4611686018427387904, -2251799813685248));
      return true;
    },
    seed: BigInt.parse('16633418754874844009').toSigned(64).toInt(),
    cases: 8,
  );
  if (tail[3] != -2755565807181461504)
    throw StateError('tail rounding: ${tail[3]}');

  for (final width in [32, 64]) {
    final tiny = width == 32 ? 1.401298464324817e-45 : double.minPositive;
    final normal = width == 32
        ? 1.1754943508222875e-38
        : 2.2250738585072014e-308;
    check(
      (tc) {
        final zero = tc.floating(
          width: width,
          low: -tiny,
          high: tiny,
          excludeLow: true,
          excludeHigh: true,
        );
        if (zero != 0 ||
            tc.floating(
                  width: width,
                  low: -0.0,
                  high: tiny,
                  excludeLow: true,
                ) !=
                tiny)
          throw StateError('incorrect zero neighbor');
        final n = tc.floating(
          width: width,
          low: normal - tiny,
          high: normal,
          excludeLow: true,
        );
        if (n != normal ||
            tc.choices.last['constraints']['smallest_nonzero_magnitude'] !=
                normal)
          throw StateError('kept subnormal after exclusion');
        return true;
      },
      seed: 1,
      cases: 24,
    );
  }
}
