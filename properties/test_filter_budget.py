import hashlib
import json
from pathlib import Path
from copy import deepcopy
import unittest

from filter_budget import examples, h, schedule, validate


class FilterBudget(unittest.TestCase):
    def test_mutations(self):
        for row in [('nine-valid', 12, -100, 100, 6), ('ten-valid', 28, -100, 100, 21),
                    ('partial', 7, 1, 1000, 1000), ('none-valid', 7, 1, 1, 2)]:
            cases = list(schedule(*row))
            self.assertEqual(len(cases), 8)
            for _, case, expected in cases:
                p, n = case['program'], case['budget']
                events = expected['trace']
                altered = deepcopy(expected)
                altered['trace'][0]['verdict'] = 'reject' if events[0]['verdict'] == 'pass' else 'pass'
                for mutant in (altered, dict(expected, trace=events[:-1]),
                               dict(expected, trace=events + [events[-1]]),
                               dict(expected, result={'status': 'unsatisfiable' if
                                    expected['result']['status'] == 'pass' else 'pass'})):
                    with self.assertRaises(ValueError):
                        validate(p, n, mutant)

    def test_changed_setting(self):
        # Suppression must make a difference at nine valid cases, never at ten.
        for row in [('nine-valid', 12, -100, 100, 6), ('ten-valid', 28, -100, 100, 21)]:
            (_, case, run), (_, _, other) = list(schedule(*row))[:2]
            changed = dict(case['program'], suppress_filter=False)
            if row[0] == 'nine-valid':
                self.assertEqual(run['trace'][:59], other['trace'])
                with self.assertRaises(ValueError):
                    validate(changed, 11, run)
            else:
                self.assertEqual(run, other)
                self.assertEqual(validate(changed, 11, run), (11, 58))

    def test_published(self):
        directory = Path(__file__).parent / 'reports'
        paths = set(json.loads((directory / 'matrix.json').read_text())['workers']) - {'rattle'}
        sizes = dict.fromkeys(('nine-valid', 'ten-valid', 'partial', 'none-valid'), 8)
        sizes['generated'] = 48
        distinct = set()
        for seed, stages in [(935507, ('-before', '')), (935511, ('-fresh',))]:
            cases = examples(seed)
            inputs = [dict(family=f, **request) for f, request, _ in cases]
            distinct.update(json.dumps(case, sort_keys=True) for case in inputs)
            digest = hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()
            for stage in stages:
                report = json.loads((directory / f'filter-budget{stage}.json').read_text())
                self.assertEqual(report['seed'], seed)
                self.assertEqual(report['hegeltest'], h.__version__)
                self.assertEqual(report['libhegel'], h._native.version())
                self.assertEqual(report['inputs'], inputs)
                self.assertEqual(report['sha256'], digest)
                self.assertEqual(set(report['workers']), paths)
                for path, rows in report['workers'].items():
                    self.assertEqual(rows.keys(), sizes.keys())
                    for family, row in rows.items():
                        if stage == '-before' and path in ('c', 'dart', 'lira'):
                            self.assertEqual(row['errors'], sizes[family])
                            self.assertTrue(row['error']['message'].lower().startswith('unsupported'))
                            self.assertEqual(inputs[row['error']['index']]['family'], family)
                        else:
                            self.assertEqual(row, dict(errors=0, differences=0, matched=sizes[family]))
        self.assertEqual(len(distinct), 128)
