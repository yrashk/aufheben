from copy import deepcopy
import unittest

from filter_budget import schedule, validate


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
