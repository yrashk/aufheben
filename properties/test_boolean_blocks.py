import json
from pathlib import Path
import unittest
from unittest.mock import patch

from boolean_blocks import generate, observe


class BooleanBlocks(unittest.TestCase):
    def test_saved_schedules(self):
        groups = generate(1465921, 32)
        for name, saved in groups.items():
            path = Path(__file__).parent / 'reports' / f'boolean-block-{name}.json'
            self.assertEqual(saved, json.loads(path.read_text()))
            rows = saved['examples']
            self.assertEqual({row['case']['budget'] for row in rows}, {11, 12, 16, 24, 32})
            visible = [row['first_difference_from_flat'] for row in rows
                       if row['first_difference_from_flat'] is not None]
            self.assertEqual(len(visible), dict(flat=0, grouped=32, nested=31)[name])
            self.assertTrue(all(i >= 11 for i in visible))

    def test_long_schedules(self):
        for name, saved in generate(1466022, 16, long=True).items():
            path = Path(__file__).parent / 'reports' / f'boolean-long-{name}.json'
            self.assertEqual(saved, json.loads(path.read_text()))
            self.assertEqual({row['case']['budget'] for row in saved['examples']}, {33, 48, 64})

    def test_prefix_mutants(self):
        def mutate(program, seed, budget):
            trace = observe(program, seed, budget)
            if budget == 10:
                trace[-1][0]['value'] = not trace[-1][0]['value']
            return trace
        with patch('boolean_blocks.observe', side_effect=mutate):
            with self.assertRaisesRegex(ValueError, 'completed prefix'):
                generate(1465921, 1)
