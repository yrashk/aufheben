from collections import Counter
from contextlib import redirect_stderr
import hashlib
import io
import json
import unittest

from pair_shrink import REPORTS, expected
from unequal_pairs import edits, fields, run
import reference as ref


class UnequalPairs(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.data = json.loads((REPORTS / 'unequal-pairs.json').read_text())
        cls.rows = cls.data['cases']

    def test_native_and_original(self):
        before = json.loads((REPORTS / 'unequal-pairs-before.json').read_text())
        current = run()
        self.assertEqual(current['cases'], self.rows)
        keys = [json.dumps(r['case'], sort_keys=True) for r in self.rows]
        self.assertEqual(len(set(keys)), len(keys))
        raw = json.dumps([r['case'] for r in self.rows], sort_keys=True).encode()
        self.assertEqual(hashlib.sha256(raw).hexdigest(), before['inputs_sha256'])
        for k in ('hegeltest', 'libhegel'):
            self.assertEqual(current[k], self.data[k])
            self.assertEqual(before[k], current[k])
        for k in ('binding', 'core'):
            self.assertEqual(current['baseline'][k], self.data['baseline'][k])
        historical = json.loads((REPORTS / 'pair-shrink.json').read_text())
        self.assertTrue(set(keys).isdisjoint(json.dumps(r['case'], sort_keys=True)
                                             for r in historical['cases']))
        sizes = Counter(r['group'] for r in self.rows)
        failures = Counter(r['group'] for r in self.rows if r['status'] == 'fail')
        self.assertEqual(sizes, dict(initial=78, fresh=199))
        self.assertEqual(failures, dict(initial=77, fresh=197))
        self.assertEqual(sum(r['attempts'] for r in self.rows), 8774)
        self.assertEqual(Counter(r['interrupted'] for r in self.rows), {0: 249, 2: 28})
        repeated = Counter()
        for row in self.rows:
            left, right = fields(row['case']['program'])
            self.assertEqual((left['lo'], right['lo']), (0, 0))
            self.assertNotEqual(left['hi'], right['hi'])
            # The second threshold always requires one unit. The two raw
            # quantities repeat exactly when one unit also meets the first.
            if (row['status'] == 'fail' and
                    row['case']['program']['fail_at'][0] == left['scale'] + left['offset']):
                repeated[row['group']] += 1
        self.assertEqual(sum(repeated.values()), 75)
        self.assertEqual(set(self.data['workers']), {'python', 'python-frontend', 'original', 'dart'})
        for key, groups in self.data['workers'].items():
            if key != 'dart':
                self.assertEqual(current['workers'][key], groups)
            for group, size in sizes.items():
                self.assertEqual(groups[group], {'matched': failures[group] if key == 'dart' else size})
                if key != 'original':
                    old = before['workers'][key][group]
                    self.assertEqual(self.rows[old['first']['index']]['group'], group)
                    self.assertEqual(old['matched'], failures[group] - repeated[group]
                                     if key == 'dart' else size - failures[group])

    def test_probe_order_and_interruption(self):
        def probes(i):
            events = expected(self.rows[i]['case'])['trace']
            return [([n['value'] for n in e['choice_nodes']], e['verdict'], e['accepted'])
                    for e in events if e['phase'] == 'shrink']

        self.assertEqual(probes(6)[:4], [([11, 0], 'fail', False), ([0, 0], 'pass', False),
                                        ([0, 5], 'pass', False), ([0, 1], 'pass', False)])
        self.assertEqual(probes(39)[3:5], [([1], 'interrupted', False)] * 2)

    def test_reference_replay(self):
        for i in (0, 6, 39, 78):
            case = self.rows[i]['case']
            for name, message, event in edits(case, expected(case)):
                with self.subTest(index=i, edit=name):
                    p = message['program']
                    seen = []

                    def visit(tc):
                        price = tc.draw(ref.compile_generator(p))
                        seen.append(ref.encode(price))
                        if seen[-1] >= p['fail_at']:
                            raise ref.Counterexample(price)

                    invalid = name.startswith('exclude')
                    error = ref.h.DidNotReproduce if invalid or name == 'raised' else ref.Counterexample
                    with redirect_stderr(io.StringIO()), self.assertRaises(error):
                        ref.h.run(visit, database=None, reproduce_blob=message['blob'])
                    self.assertEqual(seen, [] if invalid else event['event']['draws'] * (4 if name == 'raised' else 1))
