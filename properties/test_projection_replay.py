from copy import deepcopy
import unittest

from projection_replay import inputs, probes, samples, variants
from test_wide_replay import report
from wide_replay import envelope, mismatch, tape


class ProjectionReplay(unittest.TestCase):
    def test_changed_formula(self):
        row = samples(1473101)[0]
        self.assertEqual((row['seed'], row['raw']), (0, -1))
        cases = {k: (req, event, raw) for k, req, event, raw in probes(row)}
        req, expected, raw = cases['filtered']
        self.assertEqual(expected['draws'], [4])
        self.assertEqual(expected['choice_nodes'][0]['value'], -1)
        self.assertEqual(cases['raised'][1]['verdict'], 'pass')
        self.assertEqual(cases['lowered'][1]['verdict'], 'pass')
        good = dict(event=expected, blob=req['blob'])
        self.assertIsNone(mismatch(good, expected, raw))
        # A changed predicate must never reuse the previous failure decision.
        for name in ('raised', 'lowered', 'rejected', 'excluded'):
            self.assertTrue(mismatch(good, *cases[name][1:]))
        for field in ('choice', 'draws', 'tape'):
            bad = deepcopy(good)
            if field == 'choice':
                bad['event']['choice_nodes'][0]['value'] = 4
            elif field == 'draws':
                bad['event']['draws'] = [-1]
            else:
                bad['blob'] = envelope(tape(4))
            self.assertTrue(mismatch(bad, expected, raw))

    def test_published(self):
        before = report('projection-replay-before')
        rows = samples(1473101)
        self.assertEqual(before['examples'], rows)
        self.assertEqual(before['inputs'], inputs(rows))
        names = {name for name, *_ in variants(rows[0])}
        self.assertEqual(len(names), 8)
        self.assertEqual(before['workers'].keys(), report('affine-filter')['workers'].keys())
        for key, result in before['workers'].items():
            if key in ('ada', 'cobol', 'lira', 'pascal', 'fortran', 'c'):
                self.assertEqual(result['groups']['filtered']['differences'], 10)
                self.assertEqual(result['groups']['rejected']['untested'], 10)
            elif key in ('dart', 'blood', 'zig', 'clever'):
                self.assertEqual(result['groups']['rejected']['differences'], 10)
            elif key == 'lua':
                self.assertEqual(result['matched'], 2)
            else:
                self.assertEqual(result['matched'], 10)
