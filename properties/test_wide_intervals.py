from copy import deepcopy
import json
from pathlib import Path
import unittest

from conformance import compare
from oracle import record
from reference import encode
from wide_intervals import cases


class WideIntervals(unittest.TestCase):
    def test_published_intervals(self):
        data = json.loads((Path(__file__).parent / 'reports/wide-intervals.json').read_text())
        rows = data['examples']
        self.assertEqual(rows, [dict(case=case) for case in cases()])
        self.assertEqual(len(rows), 126)
        for pos, neg in zip(rows[::2], rows[1::2]):
            a, b = pos['case']['program'], neg['case']['program']
            self.assertEqual((b['lo'], b['hi']), (-a['hi']-1, -a['lo']-1))

    def test_crossing_signed_limit(self):
        offsets = []
        for shift in (-1, 0, 1):
            hi = 2**127 + shift
            p = dict(kind='integer', lo=hi-3, hi=hi)
            run = record(p, 42, 8)
            offsets.append([e['draws'][0] - p['lo'] for e in run['trace']])
            wire = encode(run)
            changed = deepcopy(wire)
            # Rounding each legal choice to binary64 erases the differences.
            self.assertEqual(float(p['lo']), float(hi))
            changed['trace'][1]['choice_nodes'][0]['constraints']['min_value'] = encode(hi)
            self.assertEqual(compare(wire, changed)['category'], 'generate:.choice_nodes')
        self.assertEqual(offsets[0], [0, 1, 2, 2, 1, 2, 3, 1])
        self.assertEqual(offsets[1], [0, 0, 2, 0, 2, 0, 2, 3])
        self.assertEqual(offsets[1], offsets[2])
