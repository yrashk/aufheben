import json
import math
from pathlib import Path
import unittest

from boolean_boundaries import SUBSETS, TINY, generate, g, h, variants, validate


class BooleanBoundaries(unittest.TestCase):
    def test_saved_decisions(self):
        directory = Path(__file__).parent / 'reports'
        reports = {name: json.loads((directory / f'boolean-{name}.json').read_text())
                   for name in SUBSETS}
        self.assertEqual(generate(1464091, 16), reports)
        decisions = [e['case'] for e in reports['decision']['examples']]
        self.assertEqual(len({(c['seed'], c['budget']) for c in decisions}), 16)
        self.assertEqual({c['budget'] for c in decisions}, {1, 2, 3, 4, 8, 16})
        for left, right in zip(decisions[::2], decisions[1::2], strict=True):
            self.assertEqual(math.nextafter(left['program']['p'], 1.), right['program']['p'])

    def test_fresh_campaign(self):
        directory = Path(__file__).parent / 'reports'
        self.assertEqual(generate(1464191, 32), {
            name: json.loads((directory / f'boolean-{name}-fresh.json').read_text())
            for name in SUBSETS})

    def test_rounded_probability(self):
        cases = list(variants(1543962, 1))
        cases[1][1]['program']['p'] = cases[0][1]['program']['p']
        with self.assertRaisesRegex(ValueError, 'decision change'):
            validate(cases)

    def test_forced_prefix(self):
        # A tiny positive probability still consumes a random word, even
        # though its 64-bit threshold truncates to zero.
        def run(p):
            rows = []
            def body(tc):
                if p is not None:
                    tc.draw(g.weighted_booleans(p))
                rows.append([tc.draw(g.booleans()) for _ in range(4)])
            h.run(body, seed=42, test_cases=8, database=None, print_blob=False,
                  phases=[h.Phase.generate])
            return rows
        plain = run(None)
        self.assertEqual(run(0.), plain)
        self.assertEqual(run(1.), plain)
        self.assertEqual(run(TINY), run(.5))
        self.assertNotEqual(run(TINY), plain)
