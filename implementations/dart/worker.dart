import 'dart:io';
import 'dart:convert';

import 'lib/hegel.dart';

Object Function(TestCase) compile(Map p) {
  final kind = p['kind'];
  final fields = switch (kind) {
    'boolean' => {'kind'},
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
    _ => tc.integer(p['lo'], p['hi']),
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
      'integer' => (spec['lo'] as int, spec['hi'] as int),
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
      stdout.writeln(jsonEncode(run(jsonDecode(line))));
    } catch (e) {
      stdout.writeln(jsonEncode({'error': e.toString()}));
    }
  }
}
