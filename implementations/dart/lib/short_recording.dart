part of 'hegel.dart';

// RFC 1951 fixed codes for V1 bodies below miniz_oxide's 48-byte dynamic
// block threshold. See LICENSE.miniz. With at most 47 bytes the entire
// match history fits in the search budget. Position zero is the sentinel.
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

  void code(int value, int width) {
    for (var i = width - 1; i >= 0; i--) {
      emit((value >> i) & 1, 1);
    }
  }

  void literal(int symbol) {
    if (symbol < 144) {
      code(48 + symbol, 8);
    } else if (symbol < 256) {
      code(400 + symbol - 144, 9);
    } else {
      // Maximum possible match length here is 45 (symbol 274).
      code(symbol - 256, 7);
    }
  }

  (int, int) match(int i) {
    var longest = 2, distance = 0;
    for (var j = i - 1; j > 0; j--) {
      var n = 0;
      while (i + n < data.length && data[i + n] == data[j + n]) {
        n++;
      }
      if (n > longest) {
        longest = n;
        distance = i - j;
      }
    }
    return (longest, distance);
  }

  const lengths = [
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
  ];
  const distances = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33];
  emit(3, 3);
  for (var i = 0; i < data.length;) {
    final (n, d) = match(i);
    if (d == 0 || match(i + 1).$1 > n) {
      literal(data[i++]);
      continue;
    }
    final l = lengths.lastIndexWhere((base) => base <= n);
    literal(257 + l);
    emit(n - lengths[l], max(0, l ~/ 4 - 1));
    final k = distances.lastIndexWhere((base) => base <= d);
    code(k, 5);
    emit(d - distances[k], max(0, k ~/ 2 - 1));
    i += n;
  }
  literal(256);
  if (pending != 0) out.addByte(bits);
  var a = 1, b = 0;
  for (final byte in data) {
    a = (a + byte) % 65521;
    b = (b + a) % 65521;
  }
  out.add((ByteData(4)..setUint32(0, (b << 16) | a)).buffer.asUint8List());
  return out.takeBytes();
}
