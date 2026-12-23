import 'dart:io';
import 'dart:typed_data';
import 'dart:convert';

import 'lib/hegel.dart';

BigInt big(dynamic n) {
  if (n is int) return BigInt.from(n);
  if (n is List && n.length == 2 && n.first == 'integer')
    return BigInt.parse(n.last);
  throw ArgumentError('Expected a lossless integer');
}

Object Function(TestCase) compile(Map p) {
  final kind = p['kind'];
  final fields = switch (kind) {
    'boolean' => {'kind'},
    'float' => {
      'kind',
      'width',
      for (final k in ['lo', 'hi', 'lo_open', 'hi_open'])
        if (p.containsKey(k)) k,
    },
    'uuid' => {'kind', 'version', 'allow_nil'},
    'ipv4' => p.containsKey('base') ? {'kind', 'base', 'prefix'} : {'kind'},
    'ipv6' => {'kind', 'mixed'},
    'integer' => {'kind', 'lo', 'hi'},
    'affine' => {'kind', 'lo', 'hi', 'scale', 'offset'},
    'weighted' => {'kind', 'p'},
    'tuple' => {'kind', 'parts'},
    _ => throw UnsupportedError('unknown generator'),
  };
  if (p.length != fields.length || !fields.every(p.containsKey)) {
    throw UnsupportedError('generation only');
  }
  if (kind == 'tuple') {
    final parts = (p['parts'] as List).cast<Map>().map(compile).toList();
    if (parts.isEmpty) throw UnsupportedError('empty tuple');
    return (tc) => [for (final draw in parts) draw(tc)];
  }
  return (tc) => switch (kind) {
    'affine' =>
      tc.bigInteger(big(p['lo']), big(p['hi'])) * big(p['scale']) +
          big(p['offset']),
    'boolean' => tc.boolean(),
    'float' => tc.floating(
      width: p['width'],
      low: p['lo']?.toDouble() ?? double.negativeInfinity,
      high: p['hi']?.toDouble() ?? double.infinity,
      excludeLow: p['lo_open'] ?? false,
      excludeHigh: p['hi_open'] ?? false,
    ),
    'weighted' => tc.boolean((p['p'] as num).toDouble()),
    'uuid' => tc.uuid(version: p['version'], allowNil: p['allow_nil']),
    'ipv4' => tc.ipv4(base: p['base'], prefix: p['prefix']),
    'ipv6' => tc.ipv6(mixed: p['mixed']),
    _ => tc.bigInteger(big(p['lo']), big(p['hi'])),
  };
}

List floatValue(double value) {
  final bits = (ByteData(8)..setFloat64(0, value)).getInt64(0);
  return [
    'f64',
    BigInt.from(bits).toUnsigned(64).toRadixString(16).padLeft(16, '0'),
  ];
}

Map replay(Map p, String blob) {
  final bytes = base64Decode(blob);
  final tape = switch (bytes.first) {
    0 => bytes.sublist(1),
    1 => inflateRecording(bytes.sublist(1)),
    _ => throw FormatException('Unknown envelope'),
  };
  final data = ByteData.sublistView(Uint8List.fromList(tape));
  if (tape.length != 13 ||
      data.getUint32(0, Endian.little) != 1 ||
      tape[4] != 2) {
    throw FormatException('Expected one float choice');
  }
  final raw = data.getFloat64(5, Endian.little);
  final (value, tc) = replayFloat(
    raw,
    width: p['width'],
    low: p['lo']?.toDouble() ?? double.negativeInfinity,
    high: p['hi']?.toDouble() ?? double.infinity,
    excludeLow: p['lo_open'] ?? false,
    excludeHigh: p['hi_open'] ?? false,
  );
  final output = ByteData(14)
    ..setUint32(1, 1, Endian.little)
    ..setUint8(5, 2)
    ..setFloat64(6, raw, Endian.little);
  return {
    'event': {
      'draws': [floatValue(value)],
      'phase': 'final',
      'verdict': 'fail',
      'choice_nodes': tc.choices,
    },
    'blob': base64Encode(output.buffer.asUint8List()),
  };
}

int compareTuple(List left, List right) {
  for (var i = 0; i < left.length && i < right.length; i++) {
    final x = left[i], y = right[i];
    final order = x is List
        ? compareTuple(x, y)
        : (x as BigInt).compareTo(big(y));
    if (order != 0) return order;
  }
  return left.length.compareTo(right.length);
}

Map replayTuple(Map program, String blob) {
  final p = Map.of(program)
    ..remove('fail_at')
    ..remove('fail_through');
  // Reuse the generator's field validation before decoding any choices.
  compile(p);
  final bounds = <(BigInt, BigInt)>[];
  Object Function(List<BigInt>) field(Map part) {
    if (part['kind'] == 'tuple') {
      final parts = (part['parts'] as List).cast<Map>().map(field).toList();
      return (raw) => [for (final apply in parts) apply(raw)];
    }
    if (!{'integer', 'affine'}.contains(part['kind'])) {
      throw UnsupportedError('Expected an integer tuple');
    }
    final i = bounds.length;
    bounds.add((big(part['lo']), big(part['hi'])));
    if (part['kind'] == 'integer') return (raw) => raw[i];
    return (raw) => raw[i] * big(part['scale']) + big(part['offset']);
  }

  final project = field(p);
  final (raw, tc) = replayIntegers(blob, bounds);
  final value = project(raw) as List;
  final fails =
      !program.containsKey('fail_at') ||
      (compareTuple(value, program['fail_at']) >= 0 &&
          (!program.containsKey('fail_through') ||
              compareTuple(value, program['fail_through']) <= 0));
  return {
    'event': {
      'phase': 'final',
      'draws': [value],
      'choice_nodes': tc.choices,
      'verdict': fails ? 'fail' : 'pass',
    },
    'blob': integerRecording(raw),
  };
}

Map replayList(Map p, String blob) {
  const fields = {
    'kind',
    'minimum',
    'maximum',
    'lo',
    'hi',
    'fail_at',
    'fail_through',
  };
  final n = p['minimum'];
  if (n is! int || p['maximum'] is! int || !p.keys.every(fields.contains)) {
    throw UnsupportedError('Expected an integer list');
  }
  final (values, tc) = replayBoundedIntegerList(
    blob,
    big(p['lo']),
    big(p['hi']),
    minimum: n,
    maximum: p['maximum'],
  );
  final sum = values.fold(BigInt.zero, (a, b) => a + b);
  final fails =
      p.containsKey('fail_at') &&
      sum >= big(p['fail_at']) &&
      (!p.containsKey('fail_through') || sum <= big(p['fail_through']));
  return {
    'event': {
      'phase': 'final',
      'draws': [values],
      'choice_nodes': tc.choices,
      'verdict': fails ? 'fail' : 'pass',
    },
    'blob': boundedIntegerRecording(values, minimum: n, maximum: p['maximum']),
  };
}

Map replayCount(Map p, String blob) {
  const fields = {
    'kind',
    'lo',
    'hi',
    'sized',
    'fail_at',
    'fail_through',
    'multiple_of',
    'even_only',
  };
  if (!p.keys.every(fields.contains) ||
      big(p['lo']) != BigInt.zero ||
      !p.containsKey('fail_at')) {
    throw UnsupportedError('Expected a zero-based count and a predicate');
  }
  final (values, tc) = replayCounted(
    blob,
    big(p['hi']),
    sized: p['sized'] ?? false,
  );
  final n = BigInt.from(values.length);
  final value = p['kind'] == 'counted-sum'
      ? values.fold<BigInt>(BigInt.zero, (sum, reading) => sum + reading)
      : n;
  if ((p['even_only'] == true && value.isOdd) ||
      value % big(p['multiple_of'] ?? 1) != BigInt.zero) {
    throw const FormatException('Value excluded by filter');
  }
  final fails =
      value >= big(p['fail_at']) &&
      (!p.containsKey('fail_through') || value <= big(p['fail_through']));
  final draws = [n, ...values];
  return {
    'event': {
      'phase': 'final',
      'draws': draws,
      'choice_nodes': tc.choices,
      'verdict': fails ? 'fail' : 'pass',
    },
    'blob': integerRecording(draws),
  };
}

Map run(Map r) {
  final p = r['program'] as Map;
  if (r['op'] == 'replay' &&
      (p['kind'] == 'counted' || p['kind'] == 'counted-sum'))
    return replayCount(p, r['blob']);
  if (r['op'] == 'replay' && p['kind'] == 'list')
    return replayList(p, r['blob']);
  if (r['op'] == 'replay' && p['kind'] == 'tuple')
    return replayTuple(p, r['blob']);
  final affine = p['kind'] == 'affine';
  if (r['op'] == 'replay' && (p['kind'] == 'integer' || affine)) {
    if (!p.containsKey('fail_at'))
      throw UnsupportedError('Missing failure condition');
    if (!p.keys.every(
      {
        if (affine) ...['scale', 'offset'],
        'kind',
        'lo',
        'hi',
        'fail_at',
        'fail_through',
        'even_only',
        'multiple_of',
      }.contains,
    )) {
      throw UnsupportedError('Unsupported integer replay option');
    }
    final (raw, tc) = replayInteger(r['blob'], big(p['lo']), big(p['hi']));
    final x = affine ? raw * big(p['scale']) + big(p['offset']) : raw;
    final reject =
        (p['even_only'] == true && x.isOdd) ||
        (p.containsKey('multiple_of') &&
            x % big(p['multiple_of']) != BigInt.zero);
    final fail =
        p.containsKey('fail_at') &&
        x >= big(p['fail_at']) &&
        (!p.containsKey('fail_through') || x <= big(p['fail_through']));
    return {
      'event': {
        'phase': 'final',
        'draws': [x],
        'choice_nodes': tc.choices,
        'verdict': reject
            ? 'reject'
            : fail
            ? 'fail'
            : 'pass',
      },
      'blob': integerBlob(raw),
    };
  }
  final dependent = p['kind'] == 'dependent';
  if (r['op'] == 'replay' && p['kind'] == 'float') return replay(p, r['blob']);
  if (r.containsKey('op')) {
    throw UnsupportedError('generation only');
  }
  final seed = r['seed'];
  final trace = [];
  final signedSeed = seed is List
      ? BigInt.parse(seed[1]).toSigned(64).toInt()
      : seed as int;
  final byTotal = p['kind'] == 'counted-sum';
  if (byTotal || p['kind'] == 'counted') {
    if (byTotal && (p['shrink'] is! bool || !p.containsKey('fail_at'))) {
      throw UnsupportedError(
        'Total generation needs a threshold and a boolean shrink option',
      );
    }
    if (p['lo'] != 0 ||
        !p.keys.every(
          {
            'kind',
            'lo',
            'hi',
            'sized',
            'multiple_of',
            if (byTotal) 'shrink',
            'fail_at',
            'fail_through',
          }.contains,
        )) {
      throw UnsupportedError('unsupported counted program');
    }
    if (p.containsKey('fail_at')) {
      void collect(CountedEvent e) => trace.add({
        'draws': e.tape,
        'phase': e.phase,
        'verdict': e.verdict,
        'choice_nodes': e.phase == 'unreported' ? null : e.testCase.choices,
        if (e.phase == 'shrink') 'accepted': e.accepted,
      });
      final status = byTotal
          ? checkReadingTotal(
              shrink: p['shrink'],
              maximum: p['hi'],
              seed: signedSeed,
              cases: r['budget'],
              multipleOf: p['multiple_of'] ?? 1,
              sized: p['sized'] ?? false,
              failAt: p['fail_at'],
              failThrough: p['fail_through'],
              observe: collect,
            )
          : checkReadingCount(
              maximum: p['hi'],
              seed: signedSeed,
              cases: r['budget'],
              multipleOf: p['multiple_of'] ?? 1,
              sized: p['sized'] ?? false,
              ignoreBelow: p['fail_at'],
              minimumExclusive: p['fail_through'] ?? p['hi'],
              observe: collect,
            );
      return {
        'trace': trace,
        'result': status == 'filter_too_much'
            ? {'status': 'health_check', 'check': status}
            : {
                'status': status,
                if (status == 'fail') ...{
                  'draws': trace.last['draws'],
                  'blob': integerRecording(
                    (trace.last['draws'] as List<int>)
                        .map(BigInt.from)
                        .toList(),
                  ),
                },
              },
      };
    }
    final status = generateCounted(
      (_) {},
      maximum: p['hi'],
      seed: signedSeed,
      cases: r['budget'],
      sized: p['sized'] ?? false,
      multipleOf: p['multiple_of'] ?? 1,
      observe: (tc, draws, passed) => trace.add({
        'draws': draws,
        'verdict': passed ? 'pass' : 'reject',
        'phase': 'generate',
        'choice_nodes': tc.choices,
      }),
    );
    return {
      'trace': trace,
      'result': status == 'filter_too_much'
          ? {'status': 'health_check', 'check': status}
          : {'status': status},
    };
  }
  if ((p['kind'] == 'integer' || affine) &&
      p.keys.any({'multiple_of', 'even_only', 'suppress_filter'}.contains)) {
    final base = Map.of(p);
    final divisor = big(base.remove('multiple_of') ?? 1);
    if (divisor <= BigInt.zero) throw ArgumentError('Expected positive divisor');
    final bool even = base.remove('even_only') ?? false;
    final bool suppress = base.remove('suppress_filter') ?? false;
    final sample = compile(base);
    final result = checkFiltered((tc) {
      final x = sample(tc) as BigInt;
      final reject = (even && x.isOdd) || x % divisor != BigInt.zero;
      trace.add({
        'draws': [x],
        'verdict': reject ? 'reject' : 'pass',
        'phase': 'generate',
        'choice_nodes': tc.choices,
      });
      return reject ? null : true;
    }, seed: signedSeed, cases: r['budget'], suppressFilter: suppress);
    return {
      'trace': trace,
      'result': result.status == 'filter_too_much'
          ? {'status': 'health_check', 'check': result.status}
          : {'status': result.status},
    };
  }
  final draw = compile(dependent ? {...p, 'kind': 'integer'} : p);
  bool record(Object value, TestCase tc) {
    if (value is double) value = floatValue(value);
    trace.add({
      'draws': dependent ? value : [value],
      'verdict': 'pass',
      'phase': 'generate',
      'choice_nodes': tc.choices,
    });
    return true;
  }

  if (dependent) {
    final range = (big(p['lo']), big(p['hi']));
    checkProduct(
      [range, range, const BetweenPrevious()],
      record,
      seed: signedSeed,
      cases: r['budget'],
    );
  } else if (p['kind'] == 'tuple' && r['budget'] > 10) {
    Object shape(Map spec) => switch (spec['kind']) {
      'tuple' => (spec['parts'] as List).cast<Map>().map(shape).toList(),
      'boolean' => .5,
      'weighted' => spec['p'] as num,
      'integer' => (big(spec['lo']), big(spec['hi'])),
      'affine' => MappedInteger((
        big(spec['lo']),
        big(spec['hi']),
      ), (x) => x * big(spec['scale']) + big(spec['offset'])),
      _ => throw UnsupportedError('unknown field'),
    };
    checkProduct(
      shape(p) as List<Object>,
      record,
      seed: signedSeed,
      cases: r['budget'],
    );
  } else {
    check((tc) => record(draw(tc), tc), seed: signedSeed, cases: r['budget']);
  }
  return {
    'trace': trace,
    'result': {'status': 'pass'},
  };
}

Future<void> main() async {
  await for (final line
      in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    try {
      stdout.writeln(
        jsonEncode(
          run(jsonDecode(line)),
          toEncodable: (dynamic n) {
            if (n is BigInt)
              return n.abs().bitLength < 64
                  ? n.toInt()
                  : ['integer', n.toString()];
            throw ArgumentError('Unknown JSON value');
          },
        ),
      );
    } catch (e) {
      stdout.writeln(jsonEncode({'error': e.toString()}));
    }
  }
}
