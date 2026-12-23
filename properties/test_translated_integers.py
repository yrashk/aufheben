import copy
import json
from pathlib import Path
import unittest

import oracle
from translated_integers import compare, generate, offsets


class TranslationTests(unittest.TestCase):
    def test_campaign(self):
        reports = generate(1471009, 40)
        directory = Path(__file__).parent / 'reports'
        self.assertEqual(len(reports), 4)
        for name, report in reports.items():
            self.assertEqual(report, json.loads((directory / f'translate-{name}.json').read_text()))
            cases = [x['case'] for x in report['examples']]
            self.assertEqual(len(cases), 40)
            self.assertEqual({x['budget'] for x in cases}, {1, 2, 10, 11, 31})
            self.assertEqual({x['program']['hi'] < 0 for x in cases}, {True, False})
            self.assertTrue(all(min(abs(x['program']['lo']), abs(x['program']['hi'])) > 2**128
                                for x in cases))
            self.assertTrue(any(x['program']['hi'] == x['program']['lo'] for x in cases))
            self.assertTrue(any(abs(x['program']['hi']) >= 2**1024 for x in cases))

    def test_fresh_seed(self):
        reports = generate(1471013, 96)
        directory = Path(__file__).parent / 'reports'
        for name, report in reports.items():
            self.assertEqual(report, json.loads((directory / f'shift-{name}.json').read_text()))

    def test_compare_offsets_and_tape_separately(self):
        histories = []
        for bits in [200, 500]:
            p = dict(kind='dependent', lo=2**bits, hi=2**bits+256)
            trace = oracle.record(p, 688, 12)['trace']
            histories.append(offsets(p, trace, 12))
        compare(*histories)
        self.assertEqual(histories[0][1], [132, 210, 184])
        changed = copy.deepcopy(trace)
        # The draw is still legal and its tape is consistent.
        changed[1]['draws'][2] += 1
        changed[1]['choice_nodes'][2]['value'][1] = str(changed[1]['draws'][2])
        with self.assertRaisesRegex(ValueError, 'offsets'):
            compare(histories[0], offsets(p, changed, 12))
        # Identical callback, but the worker reused the parent bounds.
        trace[1]['choice_nodes'][2]['constraints'] = trace[1]['choice_nodes'][0]['constraints']
        with self.assertRaisesRegex(ValueError, 'tape'):
            offsets(p, trace, 12)
