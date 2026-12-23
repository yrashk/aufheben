import json
from pathlib import Path
import unittest

from interval_replay import FAMILIES, generate, h, intervals, probes
from recheck import replay_difference


class IntervalReplay(unittest.TestCase):
    def test_membership(self):
        for x in (-2**64, -1, 0, 1, 2**64):
            variants = list(intervals(x))
            self.assertEqual(len(variants), 5)
            for _, lo, hi, fails in variants:
                self.assertEqual(lo <= x <= hi, fails)
            # The lower and upper endpoint mutations must each be detectable.
            for mutant in (lambda a,b: a < x <= b, lambda a,b: a <= x < b):
                self.assertTrue(any(mutant(a,b) != fails for _,a,b,fails in variants))

    def test_saved_programs_and_oracle(self):
        directory = Path(__file__).parent / 'reports'
        data = json.loads((directory / 'interval-replay.json').read_text())
        self.assertEqual(data['hegeltest'], h.__version__)
        self.assertEqual(data['libhegel'], h._native.version())
        self.assertEqual(set(data['inputs']), set(FAMILIES))
        for family in FAMILIES:
            rows = data['inputs'][family]
            cases = generate(family, data['seed'], data['cases'])
            self.assertEqual([r['case'] for r in rows], cases)
            self.assertGreater(len({r['case']['budget'] for r in rows if r['exercised']}), 1)
            for row in rows:
                variants = list(probes(row['case']))
                self.assertEqual(len(variants), 5 if row['exercised'] else 0)
                for label, req, expected in variants:
                    event = expected['trace'][-1]
                    # A worker that accepts the blob but reuses the previous
                    # verdict or loses a choice must fail the comparison.
                    response = dict(event=event, blob=req['blob'])
                    self.assertIsNone(replay_difference(expected, response, exact_blob=True))
                    for change in [dict(verdict='pass' if event['verdict']=='fail' else 'fail'),
                                   dict(choice_nodes=None)]:
                        response['event'] = dict(event, **change)
                        self.assertEqual(replay_difference(expected, response)['category'], 'replay:event')
