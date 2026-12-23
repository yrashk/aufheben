import json
import unittest
from copy import deepcopy
from pathlib import Path

from address_laws import generate, validate, variants
import oracle


class AddressLaws(unittest.TestCase):
    def test_frozen_controls(self):
        self.check_sample('law', 1468201, 32, 20)
        self.check_sample('next', 1468307, 16, 13)

    def check_sample(self, sample, seed, count, changes):
        groups = generate(seed, count)
        for name, report in groups.items():
            path = Path(__file__).parent / 'reports' / f'address-{sample}-{name}.json'
            self.assertEqual(json.loads(path.read_text()), report)
        pairs = groups['pair']['examples']
        self.assertEqual(sum(x['first_change'] == 11 for x in pairs), changes)
        self.assertTrue(all((x['case']['budget'] > 10) == (x['first_change'] == 11)
                            for x in pairs))
        self.assertEqual({x['case']['program']['version'] for x in groups['version']['examples']},
                         set(range(1, 6)))
        for name, field in [('mixed', 'v6_count'), ('nullable', 'nil_count')]:
            self.assertTrue(any(0 < x[field] < x['case']['budget'] for x in groups[name]['examples']))

    def test_copy_and_masks(self):
        runs = {k: oracle.record(p, 1, 11)['trace'] for k, p in variants(4, 0, 0)}
        self.assertEqual(validate(runs, 4), 11)
        self.assertEqual(runs['pair'][10]['draws'], [(18402, 18402)])
        self.assertEqual(runs['plain'][10]['draws'], ['0000000000000800000000000000001f'])
        for name in ('version', 'pair', 'gate', 'interval', 'family'):
            bad = deepcopy(runs)
            bad[name][1]['choice_nodes'][0]['was_forced'] = True
            with self.subTest(name=name), self.assertRaises(ValueError):
                validate(bad, 4)
        runs['version'][10]['draws'] = runs['plain'][10]['draws']
        with self.assertRaisesRegex(ValueError, 'mask'):
            validate(runs, 4)
