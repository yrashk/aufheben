import json
from pathlib import Path
import unittest

from landmark_pools import cases
from oracle import record


class LandmarkPools(unittest.TestCase):
    def test_published_cases_and_reductions(self):
        reports = Path(__file__).parent / 'reports'
        published = json.loads((reports / 'landmark-pools.json').read_text())
        self.assertEqual(published['examples'], [dict(case=c) for c in cases()])
        self.assertEqual(len({(c['program']['lo'], c['program']['hi']) for c in cases()}), 84)
        original = json.loads((reports / 'clever-scalar.json').read_text())
        historical = json.loads((reports / 'v-landmarks-before.json').read_text())
        inputs = {b['family']: b['inputs'] for b in original['batches']}
        self.assertEqual({b['family'] for b in historical['batches']},
                         {'integer-byte-window', 'int32-window'})
        for batch in historical['batches']:
            self.assertEqual(batch['inputs'], inputs[batch['family']])
            witness, = batch['findings']
            self.assertIn(witness['first'], batch['inputs'])
            reduced = witness['reduced']
            self.assertEqual(reduced['budget'], 1)
            diff = witness['difference']
            self.assertEqual(diff['category'], 'generate:.choice_nodes')
            self.assertEqual(diff['call'], 0)
            self.assertEqual(diff['rust'], diff['candidate'] + 1)
            trace = record(reduced['program'], reduced['seed'], reduced['budget'])['trace']
            self.assertEqual(trace[0]['choice_nodes'][0]['value'], diff['rust'])
