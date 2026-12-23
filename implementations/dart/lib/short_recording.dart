part of 'hegel.dart';

// V1 single-block DEFLATE following miniz_oxide 0.8.9 level six.
// See LICENSE.miniz and RFC 1951 sections 3.2–3.3.
const _lengthBases = [
  3,
  4,
  5,
  6,
  7,
  8,
  9,
  10,
  11,
  13,
  15,
  17,
  19,
  23,
  27,
  31,
  35,
  43,
  51,
  59,
  67,
  83,
  99,
  115,
  131,
  163,
  195,
  227,
  258,
];
const _distanceBases = [
  1,
  2,
  3,
  4,
  5,
  7,
  9,
  13,
  17,
  25,
  33,
  49,
  65,
  97,
  129,
  193,
  257,
  385,
  513,
  769,
  1025,
  1537,
  2049,
  3073,
  4097,
  6145,
];
const _headerOrder = [
  16,
  17,
  18,
  0,
  8,
  7,
  9,
  6,
  10,
  5,
  11,
  4,
  12,
  3,
  13,
  2,
  14,
  1,
  15,
];

typedef _Token = (int, int, int);

Iterable<_Token> _tokens(Uint8List data) sync* {
  final prior = List.filled(data.length, 0);
  final heads = <int, int>{};
  for (var i = 1; i + 2 < data.length; i++) {
    final hash = ((data[i] << 10) ^ (data[i + 1] << 5) ^ data[i + 2]) & 32767;
    prior[i] = heads[hash] ?? 0;
    heads[hash] = i;
  }
  (int, int) match(int i, int length) {
    final limit = min(258, data.length - i);
    var d = 0, j = i;
    final groups = length < 32 ? 43 : 11;
    for (var k = 0; k < groups && length < limit; k++) {
      // The first matching suffix uses up this group of three probes.
      for (var probe = 0; probe < 3; probe++) {
        j = prior[j];
        if (j == 0) return (length, d);
        if (data[i + length - 1] != data[j + length - 1] ||
            data[i + length] != data[j + length])
          continue;
        var n = 0;
        while (n < limit && data[i + n] == data[j + n]) {
          n++;
        }
        if (n > length) {
          length = n;
          d = i - j;
        }
        break;
      }
    }
    return (length, d);
  }

  for (var i = 0; i < data.length;) {
    var (n, d) = match(i, 2);
    while (d != 0 && n < 128) {
      final longer = match(i + 1, n);
      if (longer.$2 == 0) break;
      yield (data[i++], 0, 0);
      (n, d) = longer;
    }
    if (d == 0) {
      yield (data[i++], 0, 0);
    } else {
      yield (257 + _lengthBases.lastIndexWhere((x) => x <= n), n, d);
      i += n;
    }
  }
  yield (256, 0, 0);
}

// Equal weights use symbol order, then creation order for internal nodes.
List<int> _widths(Iterable<int> symbols, int minimum, {int limit = 15}) {
  final counts = <int, int>{};
  for (final s in symbols) {
    counts[s] = (counts[s] ?? 0) + 1;
  }
  final widths = List.filled(
    counts.keys.fold(minimum, (n, i) => max(n, i + 1)),
    0,
  );
  final queue = [
    for (final e in counts.entries) (e.value, e.key, [e.key]),
  ];
  if (queue.length == 1) widths[queue.first.$2] = 1;
  var serial = widths.length;
  while (queue.length > 1) {
    queue.sort((a, b) => a.$1 == b.$1 ? b.$2 - a.$2 : b.$1 - a.$1);
    final l = queue.removeLast(), r = queue.removeLast();
    final merged = [...l.$3, ...r.$3];
    for (final i in merged) {
      widths[i]++;
    }
    queue.add((l.$1 + r.$1, serial++, merged));
  }
  if (widths.any((w) => w > limit)) {
    // miniz_oxide enforces the cap by counting slots at maximum depth.
    // Each split keeps the same capacity and frees one leaf to remove.
    final sizes = List.filled(limit + 1, 0);
    var occupied = 0;
    for (final symbol in counts.keys) {
      final depth = min(widths[symbol], limit);
      sizes[depth]++;
      occupied += 1 << (limit - depth);
    }
    while (occupied > (1 << limit)) {
      sizes[limit]--;
      var depth = limit - 1;
      while (sizes[depth] == 0) {
        depth--;
      }
      sizes[depth]--;
      sizes[depth + 1] += 2;
      occupied--;
    }
    final ranked = counts.keys.toList()
      ..sort(
        (a, b) => counts[a] == counts[b]
            ? a.compareTo(b)
            : counts[a]!.compareTo(counts[b]!),
      );
    for (var depth = 1; depth <= limit; depth++) {
      for (var i = 0; i < sizes[depth]; i++) {
        widths[ranked.removeLast()] = depth;
      }
    }
  }
  return widths;
}

Iterable<_Token> _runs(List<int> widths) sync* {
  for (var i = 0; i < widths.length;) {
    final start = i, w = widths[i++];
    while (i < widths.length && widths[i] == w) {
      i++;
    }
    var n = i - start;
    if (w != 0) {
      yield (w, 0, 0);
      n--;
    }
    while (n >= 3) {
      final k = min(n, w == 0 ? 138 : 6);
      yield w != 0
          ? (16, k - 3, 2)
          : k <= 10
          ? (17, k - 3, 3)
          : (18, k - 11, 7);
      n -= k;
    }
    while (n-- > 0) {
      yield (w, 0, 0);
    }
  }
}

Uint8List _packShort(Uint8List data) {
  final out = BytesBuilder()..add([1, 0x78, 0x9c]);
  var bits = 0, pending = 0;
  void emit(int value, int width) {
    bits |= value << pending;
    pending += width;
    while (pending >= 8) {
      out.addByte(bits & 255);
      bits >>= 8;
      pending -= 8;
    }
  }

  void Function(int) table(List<int> widths) {
    final codes = List.filled(widths.length, 0);
    var code = 0;
    for (var w = 1; w <= widths.reduce(max); w++) {
      code <<= 1;
      for (var i = 0; i < widths.length; i++) {
        if (widths[i] == w) codes[i] = code++;
      }
    }
    return (int symbol) {
      for (var i = widths[symbol] - 1; i >= 0; i--) {
        emit((codes[symbol] >> i) & 1, 1);
      }
    };
  }

  int distance(int d) => _distanceBases.lastIndexWhere((x) => x <= d);
  final tokens = _tokens(data).toList();
  final List<int> lit, dist;
  if (data.length < 48) {
    emit(3, 3);
    lit = List.generate(
      288,
      (i) => i < 144
          ? 8
          : i < 256
          ? 9
          : i < 280
          ? 7
          : 8,
    );
    dist = List.filled(32, 5);
  } else {
    lit = _widths(tokens.map((t) => t.$1), 257);
    dist = _widths([
      for (final t in tokens)
        if (t.$3 != 0) distance(t.$3),
    ], 1);
    final runs = _runs([...lit, ...dist]).toList();
    final header = _widths(runs.map((t) => t.$1), 19, limit: 7);
    final code = table(header);
    final n = max(4, 1 + _headerOrder.lastIndexWhere((i) => header[i] != 0));
    emit(5, 3);
    emit(lit.length - 257, 5);
    emit(dist.length - 1, 5);
    emit(n - 4, 4);
    for (final i in _headerOrder.take(n)) {
      emit(header[i], 3);
    }
    for (final (s, v, w) in runs) {
      code(s);
      emit(v, w);
    }
  }
  final literal = table(lit), offset = table(dist);
  for (final (s, n, d) in tokens) {
    literal(s);
    if (d == 0) continue;
    final l = s - 257, k = distance(d);
    emit(n - _lengthBases[l], l == 28 ? 0 : max(0, l ~/ 4 - 1));
    offset(k);
    emit(d - _distanceBases[k], max(0, k ~/ 2 - 1));
  }
  if (pending != 0) out.addByte(bits);
  var a = 1, b = 0;
  for (final byte in data) {
    a = (a + byte) % 65521;
    b = (b + a) % 65521;
  }
  out.add((ByteData(4)..setUint32(0, (b << 16) | a)).buffer.asUint8List());
  return out.takeBytes();
}
