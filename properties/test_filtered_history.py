from copy import deepcopy
import unittest

from conformance import compare
from filtered_history import campaign, inputs, validate
from test_wide_replay import report


class FilteredHistory(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rows, cls.cases, cls.digest = campaign(1473801)

    def test_witness_and_mutations(self):
        runs = {name: run for name, _, run in self.cases[0]}
        base = runs['base']
        self.assertEqual(base['result']['draws'], [32])
        self.assertEqual(len(runs['positive_short']['trace']), 7)
        self.assertEqual(runs['negative']['result']['draws'], [-26])
        row = self.rows[0]
        for phase in ('generate', 'shrink'):
            broken = deepcopy(base)
            event = next(e for e in broken['trace'] if e['phase'] == phase and e['verdict'] == 'reject')
            event['verdict'] = 'pass'
            with self.assertRaisesRegex(ValueError, 'predicate order'):
                validate(row['program'], row['budget'], broken['trace'])
            self.assertTrue(compare(base, broken))
        broken = deepcopy(base)
        next(e for e in broken['trace'] if e.get('accepted'))['accepted'] = False
        self.assertEqual(compare(base, broken)['field'], '.accepted')
        broken = deepcopy(base)
        broken['trace'][-1]['draws'] = [34]
        broken['trace'][-1]['choice_nodes'][0]['value'] = 34
        with self.assertRaisesRegex(ValueError, 'closest'):
            validate(row['program'], row['budget'], broken['trace'])

    def test_evidence(self):
        cohort = report('projection-frames')['workers'].keys()
        for suffix, batch in [('-before', (self.rows, self.cases, self.digest)),
                              ('', (self.rows, self.cases, self.digest)),
                              ('-fresh', campaign(1473923))]:
            rows, cases, digest = batch
            data = report('filtered-history' + suffix)
            self.assertEqual(data['examples'], rows)
            self.assertEqual(data['sha256'], digest)
            self.assertEqual(data['inputs'], inputs(cases))
            self.assertEqual(data['workers'].keys(), cohort)
            self.assertEqual({r['program']['offset'] for r in rows}, {0, 1})
            self.assertEqual({r['program']['fail_at'] > 0 for r in rows}, {False, True})
            names = {name for name, *_ in cases[0]}
            self.assertEqual(len(names), 9)
            for key, results in data['workers'].items():
                self.assertEqual(results.keys(), names)
                for name, result in results.items():
                    replay = name.endswith(('_replay', '_repair'))
                    short = name.endswith('_short')
                    blocked = key in ('ada', 'cobol', 'dart', 'fortran', 'lira', 'pascal')
                    blocked |= key == 'c' and suffix == '-before'
                    blocked |= key in ('kotlin', 'lua', 'prolog', 'logtalk') and not short
                    missed = blocked and not replay
                    self.assertEqual(result['counts'], {'worker' if missed else 'exact': 12},
                                     (suffix, key, name))
                    self.assertEqual('first' in result, missed)
