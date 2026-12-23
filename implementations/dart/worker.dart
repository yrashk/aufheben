import 'dart:io';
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
    'uuid' => {'kind', 'version', 'allow_nil'},
    'ipv4' => p.containsKey('base') ? {'kind', 'base', 'prefix'} : {'kind'},
    'ipv6' => {'kind', 'mixed'},
    'integer' => {'kind', 'lo', 'hi'},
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
    'boolean' => tc.boolean(),
    'weighted' => tc.boolean((p['p'] as num).toDouble()),
    'uuid' => tc.uuid(version: p['version'], allowNil: p['allow_nil']),
    'ipv4' => tc.ipv4(base: p['base'], prefix: p['prefix']),
    'ipv6' => tc.ipv6(mixed: p['mixed']),
    _ => tc.bigInteger(big(p['lo']), big(p['hi'])),
  };
}

Map run(Map r) {
  final p = r['program'] as Map;
  if (r.containsKey('op')) {
    throw UnsupportedError('generation only');
  }
  final draw = compile(p);
  final seed = r['seed'];
  final trace = [];
  final signedSeed = seed is List
      ? BigInt.parse(seed[1]).toSigned(64).toInt()
      : seed as int;
  bool record(Object value, TestCase tc) {
    trace.add({
      'draws': [value],
      'verdict': 'pass',
      'phase': 'generate',
      'choice_nodes': tc.choices,
    });
    return true;
  }

  if (p['kind'] == 'tuple' && r['budget'] > 10) {
    Object shape(Map spec) => switch (spec['kind']) {
      'tuple' => (spec['parts'] as List).cast<Map>().map(shape).toList(),
      'boolean' => .5,
      'weighted' => spec['p'] as num,
      'integer' => (big(spec['lo']), big(spec['hi'])),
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
