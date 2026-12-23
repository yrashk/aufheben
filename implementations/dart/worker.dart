import 'dart:io';
import 'dart:convert';

import 'lib/hegel.dart';

Map run(Map r) {
  final p = r['program'] as Map;
  if (r.containsKey('op') ||
      p.keys.any(
        (k) =>
            !['kind', 'lo', 'hi', if (p['kind'] == 'weighted') 'p'].contains(k),
      )) {
    throw UnsupportedError('generation only');
  }
  final seed = r['seed'];
  final trace = [];
  check(
    (tc) {
      final value = switch (p['kind']) {
        'boolean' => tc.boolean(),
        'weighted' => tc.boolean((p['p'] as num).toDouble()),
        'integer' => tc.integer(p['lo'], p['hi']),
        _ => throw UnsupportedError('unknown generator'),
      };
      trace.add({
        'draws': [value],
        'verdict': 'pass',
        'phase': 'generate',
        'choice_nodes': tc.choices,
      });
      return true;
    },
    seed: seed is List ? BigInt.parse(seed[1]).toSigned(64).toInt() : seed,
    cases: r['budget'],
  );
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
