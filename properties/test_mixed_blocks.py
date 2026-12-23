import json
from pathlib import Path
import unittest

from mixed_blocks import generate, observe, validate, variants


class MixedBlocks(unittest.TestCase):
    def test_frozen(self):
        self.check_group('block', 1467011, 32, 11)
        self.check_group('next', 1467109, 16, 5)

    def check_group(self, prefix, seed, count, visible):
        groups = generate(seed, count)
        for name, report in groups.items():
            path = Path(__file__).parent / 'reports' / f'mixed-{prefix}-{name}.json'
            self.assertEqual(report, json.loads(path.read_text()))
        rows = groups['positive']['examples']
        self.assertEqual(sum(x['unit_at_11'] for x in rows), visible)
        self.assertEqual({x['case']['budget'] for x in rows}, {11, 12, 16, 24, 32})

    def test_unit_is_not_nearest_endpoint(self):
        pos, neg = [observe(program, 1, 11) for name, program in variants(33, 65, 3, .5)
                    if name in ('positive', 'negative')]
        self.assertTrue(validate(pos, neg, 3))
        self.assertEqual([pos[10][-1]['value'], neg[10][-1]['value']], [66, -66])
        for tape, endpoint in [(pos, 65), (neg, -65)]:
            node = tape[10][-1]
            old, node['value'] = node['value'], endpoint
            with self.assertRaisesRegex(ValueError, 'Incorrect first copy'):
                validate(pos, neg, 3)
            node['value'] = old
