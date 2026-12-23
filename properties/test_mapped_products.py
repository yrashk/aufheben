import json
from pathlib import Path
import unittest

from mapped_products import generate, oracle, validate


def report(name):
    return json.loads((Path(__file__).parent / 'reports' / f'mapped-{name}.json').read_text())


class MappedProducts(unittest.TestCase):
    def test_frozen(self):
        seen = set()
        for prefix, seed, count, changed in [('first', 1473031, 24, 17), ('fresh', 1473077, 16, 13)]:
            groups = generate(seed, count)
            for name, data in groups.items():
                self.assertEqual(data, report(f'{prefix}-{name}'))
                for row in data['examples']:
                    key = json.dumps(row['case'], sort_keys=True)
                    self.assertNotIn(key, seen)
                    seen.add(key)
            rows = groups['identity']['examples']
            self.assertEqual(sum(row['first_change'] is not None for row in rows), changed)

    def test_copy_applies_destination_formula(self):
        for name, raw, expected in [
            ('bare', [47, 51, 51, 5], [47, 51, 51, 5]),
            ('identity', [51, -8, 51, 5], [51, -8, 51, 5]),
            ('mapped', [51, -8, 51, 5], [261, -8, -248, 5]),
            ('constant', [51, -8, 51, 5], [6, -8, 7, 5]),
        ]:
            case = report('first-' + name)['examples'][1]['case']
            self.assertEqual(case['seed'], 1468936)
            program = case['program']
            row = oracle.record(program, case['seed'], case['budget'])['trace'][10]
            self.assertEqual([n['value'] for n in row['choice_nodes']], raw)
            self.assertEqual(list(row['draws'][0]), expected)
            row['draws'] = [[expected[2], *expected[1:]]]
            if expected[0] != expected[2]:
                with self.assertRaisesRegex(ValueError, 'projection'):
                    validate(program, [row])
            row['draws'] = [expected]
            row['choice_nodes'].pop()
            with self.assertRaisesRegex(ValueError, 'missing'):
                validate(program, [row])

    def test_worker_partition(self):
        before, repeat, fixed = [report(k)['workers'] for k in ('before', 'repeat', 'seven')]
        self.assertEqual(set(fixed), set('ada cobol dart fortran lira pascal smalltalk'.split()))
        self.assertEqual(len(before), 42)
        self.assertEqual(set(before) - set(fixed), set(repeat))
        for group, count in [(before, 24), (repeat, 16), (fixed, None)]:
            for worker, rows in group.items():
                for name, row in rows.items():
                    size = count or (16 if name.startswith('mapped-fresh-') else 24)
                    unsupported = group is before and worker in fixed and not name.endswith('-bare.json')
                    self.assertEqual(row['matched'], 0 if unsupported else size)
                    self.assertEqual(row['errors'], size if unsupported else 0)
