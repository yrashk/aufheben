from copy import deepcopy
import json
from pathlib import Path
import unittest

from oracle import record, validate_dependent
from unsigned_seams import cases


class UnsignedSeams(unittest.TestCase):
    def test_published_sample(self):
        path = Path(__file__).parent / 'reports/unsigned-seams.json'
        rows = json.loads(path.read_text())['examples']
        self.assertEqual(rows, [dict(case=case) for case in cases()])
        self.assertEqual(len(rows), 117)
        self.assertEqual(len(set(json.dumps(r, sort_keys=True) for r in rows)), 117)

    def test_dependent_tag_threshold(self):
        high = 2**63
        low = high-1
        p = dict(kind='dependent', lo=low, hi=high)
        events = record(p, 1, 5)['trace']
        self.assertEqual([e['draws'] for e in events[:3]],
                         [[low]*3, [low, high, high], [high, low, low]])
        for index, value in ((1, ['integer', str(high)]), (2, low)):
            child = events[index]['choice_nodes'][2]
            self.assertEqual(child['value'], value)
            self.assertEqual(child['constraints']['min_value'], low)
            self.assertEqual(child['constraints']['max_value'], ['integer', str(high)])

    def test_wire_faults_keep_numeric_value(self):
        for x in (-2**63, 2**63, 2**64-1, 0, 1):
            p = dict(kind='dependent', lo=x, hi=x)
            original = record(p, 42, 1)['trace'][0]
            wrong = x if abs(x) >= 2**63 else bool(x)
            for key in ('value', 'min_value', 'max_value', 'was_forced', 'shrink_towards'):
                event = deepcopy(original)
                node = event['choice_nodes'][2]
                target = node if key in node else node['constraints']
                target[key] = 0 if key == 'was_forced' else False if key == 'shrink_towards' else wrong
                with self.subTest(x=x, key=key), self.assertRaises(ValueError):
                    validate_dependent(p, event)

    def test_wrong_parent_order(self):
        p = dict(kind='dependent', lo=2**63-1, hi=2**63)
        third = record(p, 1, 5)['trace'][2]
        bounds = third['choice_nodes'][2]['constraints']
        bounds['min_value'], bounds['max_value'] = bounds['max_value'], bounds['min_value']
        with self.assertRaisesRegex(ValueError, 'dynamic constraints'):
            validate_dependent(p, third)
