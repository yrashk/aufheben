part of 'hegel.dart';

/// Encode one V1 integer using the shortest signed little-endian representation.
String integerBlob(BigInt value) => integerRecording([value]);

/// Serialize the consumed integer prefix in draw order.
String integerRecording(List<BigInt> values) => _recordIntegers(values, false);

/// Encode a bounded list using an explicit continuation for each element
/// and a stop after the last. Equal bounds use the fixed-length format.
String boundedIntegerRecording(
  List<BigInt> values, {
  required int minimum,
  required int maximum,
}) {
  if (minimum < 0 || values.length < minimum || values.length > maximum) {
    throw ArgumentError('List length outside bounds');
  }
  return _recordIntegers(values, minimum != maximum);
}

String _recordIntegers(List<BigInt> values, bool variable) {
  final out = BytesBuilder();
  final count = variable ? 2 * values.length + 1 : values.length;
  final header = ByteData(5)..setUint32(1, count, Endian.little);
  out.add(header.buffer.asUint8List());
  for (final value in values) {
    if (variable) out.add(const [1, 1]);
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
  if (variable) out.add(const [1, 0]);
  final raw = out.takeBytes();
  if (raw.length - 1 <= 8192) {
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
  late int remaining;
  _Tape(this.data) {
    remaining = count();
  }

  factory _Tape.open(String blob) {
    final bytes = base64Decode(blob);
    if (bytes.isEmpty) throw const FormatException('Missing tape envelope');
    final raw = switch (bytes.first) {
      0 => Uint8List.sublistView(bytes, 1),
      1 => inflateRecording(bytes.sublist(1)),
      _ => throw const FormatException('Unknown tape envelope'),
    };
    return _Tape(ByteData.sublistView(raw));
  }

  bool boolean() {
    if (remaining == 0 || byte() != 1)
      throw const FormatException('Expected a list marker');
    remaining--;
    return byte() != 0;
  }

  BigInt integer(TestCase tc, BigInt low, BigInt high) {
    if (remaining == 0) throw const FormatException('Not enough choices');
    remaining--;
    if (byte() != 0) throw const FormatException('Expected an integer choice');
    final tag = byte();
    final width = integerWidth(tag);
    final start = take(width);

    var x = BigInt.zero;
    if (width != 0) {
      final hex = StringBuffer();
      for (var i = start + width - 1; i >= start; i--) {
        hex.write(data.getUint8(i).toRadixString(16).padLeft(2, '0'));
      }
      x = BigInt.parse(hex.toString(), radix: 16);
      if (tag < 5 || tag == 10) x = x.toSigned(8 * width);
    }
    if (x < low || x > high)
      throw ArgumentError('Integer outside replay domain');
    return tc._wide(low, high, x);
  }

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
  final tape = _Tape.open(blob);
  final values = <BigInt>[];
  final tc = TestCase._(null);
  for (final (low, high) in bounds) {
    values.add(tape.integer(tc, low, high));
  }
  tape.skip(tape.remaining, 0);
  return (values, tc);
}

/// Replay a list where the bounds determine which markers are forced.
/// An obligatory marker consumes a slot regardless of its stored type.
/// The forced final stop can also be reconstructed on an exhausted tape.
(List<BigInt>, TestCase) replayBoundedIntegerList(
  String blob,
  BigInt low,
  BigInt high, {
  required int minimum,
  required int maximum,
}) {
  if (minimum == maximum)
    return replayIntegerList(blob, low, high, length: minimum);
  if (low > high || minimum < 0 || minimum > maximum) {
    throw ArgumentError('Invalid list bounds');
  }
  final p = 1 - 1 / (2 + min(max(minimum, 5), (maximum - minimum) / 2));
  final tape = _Tape.open(blob);
  final values = <BigInt>[];
  final tc = TestCase._(null);
  while (true) {
    final forced = values.length < minimum || values.length == maximum;
    final more = forced ? values.length < minimum : tape.boolean();
    if (forced && tape.remaining != 0) {
      tape.skip(1, 0);
      tape.remaining--;
    }
    tc._record('boolean', more, {'p': p}, forced: forced);
    if (!more) break;
    values.add(tape.integer(tc, low, high));
  }
  tape.skip(tape.remaining, 0);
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

/// Read a count, then that many integers. Return the readings without
/// the count. The first choice on [TestCase] records the count itself.
(List<BigInt>, TestCase) replayCounted(
  String blob,
  BigInt maximum, {
  bool sized = false,
}) {
  if (maximum.isNegative) throw ArgumentError.value(maximum, 'maximum');
  final tape = _Tape.open(blob);
  final tc = TestCase._(null);
  final n = tape.integer(tc, BigInt.zero, maximum);
  if (n > BigInt.from(tape.remaining)) {
    throw const FormatException('Missing counted reading');
  }
  final limit = sized && n != BigInt.zero ? maximum ~/ n : maximum;
  final values = <BigInt>[];
  for (var i = 0; i < n.toInt(); ++i) {
    values.add(tape.integer(tc, BigInt.zero, limit));
  }
  tape.skip(tape.remaining, 0);
  return (values, tc);
}
