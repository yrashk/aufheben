part of 'hegel.dart';

/// Encode one V1 integer using the shortest signed little-endian representation.
String integerBlob(BigInt value) => integerRecording([value]);

/// Serialize the consumed integer prefix in draw order.
String integerRecording(List<BigInt> values) {
  final out = BytesBuilder();
  final header = ByteData(5)..setUint32(1, values.length, Endian.little);
  out.add(header.buffer.asUint8List());
  for (final value in values) {
    // BigInt.bitLength excludes the sign bit, including for negative values.
    final width = value.bitLength ~/ 8 + 1;
    final raw = Uint8List(6 + width);
    final view = ByteData.sublistView(raw);
    raw[1] = 10;
    view.setUint32(2, width, Endian.little);
    final hex = value
        .toUnsigned(width * 8)
        .toRadixString(16)
        .padLeft(width * 2, '0');
    for (var i = 0; i < width; i++) {
      final end = hex.length - i * 2;
      raw[6 + i] = int.parse(hex.substring(end - 2, end), radix: 16);
    }
    out.add(raw);
  }
  final raw = out.takeBytes();
  if (raw.length - 1 <= 1024) {
    final packed = _packShort(Uint8List.sublistView(raw, 1));
    if (packed.length < raw.length) return base64Encode(packed);
  }
  return base64Encode(raw);
}

// Validate every declared record, even if the callback reads only the
// first integer. Bytes after the last declared record are not choices.
class _Tape {
  final ByteData data;
  int offset = 0;
  _Tape(this.data);

  int take(int count) {
    if (count > data.lengthInBytes - offset)
      throw const FormatException('Truncated record');
    final start = offset;
    offset += count;
    return start;
  }

  int byte() => data.getUint8(take(1));
  int count() => data.getUint32(take(4), Endian.little);

  int integerWidth(int tag) {
    if (tag > 10) throw const FormatException('Unknown integer encoding');
    return tag == 10 ? count() : 1 << (tag % 5);
  }

  void skip(int n, int depth) {
    if (depth > 100) throw const FormatException('Too many nested clones');
    for (var i = 0; i < n; i++) {
      switch (byte()) {
        case 0:
          take(integerWidth(byte()));
        case 1:
          take(1);
        case 2:
          take(8);
        case 3:
          take(count());
        case 4:
          take(4 * count());
        case 5:
          skip(count(), depth + 1);
        default:
          throw const FormatException('Unknown choice type');
      }
    }
  }
}

/// Read a single integer choice. Replaying a value outside the new domain
/// is an error, even if the property would have failed on that value.
(BigInt, TestCase) replayInteger(String blob, BigInt low, BigInt high) {
  final (values, tc) = replayIntegers(blob, [(low, high)]);
  return (values.single, tc);
}

/// A fixed list uses one integer per element and no leading length choice.
/// Validate the unused tail even when [length] is zero.
(List<BigInt>, TestCase) replayIntegerList(
  String blob,
  BigInt low,
  BigInt high, {
  required int length,
}) {
  if (low > high) throw ArgumentError('Reversed integer bounds');
  RangeError.checkNotNegative(length, 'length');
  // Generate bounds lazily. An exhausted tape must fail before allocating
  // a list proportional to a requested length from the wire.
  return replayIntegers(blob, Iterable.generate(length, (_) => (low, high)));
}

/// Read one raw integer per interval, checking every remaining record.
(List<BigInt>, TestCase) replayIntegers(
  String blob,
  Iterable<(BigInt, BigInt)> bounds,
) {
  final bytes = base64Decode(blob);
  if (bytes.isEmpty) throw const FormatException('Missing tape envelope');
  final raw = switch (bytes.first) {
    0 => Uint8List.sublistView(bytes, 1),
    1 => inflateRecording(bytes.sublist(1)),
    _ => throw const FormatException('Unknown tape envelope'),
  };
  final tape = _Tape(ByteData.sublistView(raw));
  final count = tape.count();

  final values = <BigInt>[];
  final tc = TestCase._(null);
  for (final (low, high) in bounds) {
    if (values.length == count)
      throw const FormatException('Not enough choices');
    if (tape.byte() != 0)
      throw const FormatException('Expected an integer choice');
    final tag = tape.byte();
    final width = tape.integerWidth(tag);
    final start = tape.take(width);

    var x = BigInt.zero;
    if (width != 0) {
      final hex = StringBuffer();
      for (var i = start + width - 1; i >= start; i--) {
        hex.write(raw[i].toRadixString(16).padLeft(2, '0'));
      }
      x = BigInt.parse(hex.toString(), radix: 16);
      if (tag < 5 || tag == 10) x = x.toSigned(8 * width);
    }
    if (x < low || x > high)
      throw ArgumentError('Integer outside replay domain');
    values.add(tc._wide(low, high, x));
  }
  tape.skip(count - values.length, 0);
  return (values, tc);
}

/// Dart may return output before seeing the entire zlib checksum. A complete
/// stream ignores either suffix. A missing checksum cannot match both.
Uint8List inflateRecording(List<int> input) {
  final output = zlib.decode(input);
  for (final byte in [0, 255]) {
    final checked = zlib.decode([...input, ...List.filled(8, byte)]);
    if (checked.length != output.length) {
      throw const FormatException('Incomplete compressed recording');
    }
  }
  return Uint8List.fromList(output);
}
