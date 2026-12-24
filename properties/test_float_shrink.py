import copy
import json
from pathlib import Path
import unittest

from conformance import compare
import float_shrink as law
from reference import h, g

STEPS = 'inclusive interior negative collision relax threshold zeros replay repair'.split()


class ScalarFloat(unittest.TestCase):
    def test_reports(self):
        ignored = {'racket','typescript','cpp-adapted'}
        unsupported = {'ada','c','cobol','fortran','pascal','kotlin','cpp','lua'}
        replay = ignored | {'java','go','python','python-frontend'}
        seen = set()
        for suffix, seed in [('',1586101),('-fresh',1586259)]:
            rows, cases, digest = law.campaign(seed)
            seen.update(json.dumps(row,sort_keys=True) for row in rows)
            report = json.loads(Path(f'reports/float-shrink{suffix}.json').read_text())
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            self.assertEqual(set(report['workers']), unsupported | replay)
            passes = sum(h[5][2]['result']['status']=='pass' for h in cases)
            self.assertTrue(0 < passes < len(rows))
            for worker, groups in report['workers'].items():
                self.assertEqual(list(groups), STEPS)
                for step, group in groups.items():
                    category = 'generate:.verdict' if worker in ignored else 'worker'
                    if step in ('replay','repair'):
                        category = 'replay:error' if worker in unsupported else (
                            'exact' if step=='replay' else 'replay:event')
                    expected = {category:12}
                    if step == 'threshold' and worker in ignored | {'python','python-frontend'}:
                        expected = {'exact':passes,category:12-passes}
                    self.assertEqual(group['counts'], expected, (worker,step))
        self.assertEqual(len(seen),23)

    def test_raw_decisions(self):
        steps = {name:run for name,_,run in law.probes(32,24,0.875,1,0,1)}
        narrow = steps['collision']
        self.assertEqual(narrow['result']['blob'],'AAEAAAACAAAAAAAAcEE=')
        self.assertEqual([e['verdict'] for e in narrow['trace'][6:-1]], ['fail','fail','pass'])
        self.assertEqual(steps['relax']['trace'][-2]['verdict'],'fail')
        for index, field in [(7,'accepted'),(8,'verdict')]:
            mutant = copy.deepcopy(narrow)
            mutant['trace'][index][field] = True if field=='accepted' else 'fail'
            self.assertEqual(compare(narrow,mutant)['field'],'.'+field)
        mutant = copy.deepcopy(narrow)
        del mutant['trace'][7]
        self.assertIsNotNone(compare(narrow,mutant))
        self.assertEqual(steps['interior']['result']['blob'],'AAEAAAACAAAAAAAA4D8=')

    def test_negative_zero(self):
        for signed, blob in [(True,'AAEAAAACAAAAAAAAAIA='),(False,'AAEAAAACAAAAAAAA8L8=')]:
            import math
            seen = []
            def body(tc):
                x = tc.draw(g.floats(width=32,min_value=-1.,max_value=0.))
                seen.append(x)
                if x < 0 or signed and math.copysign(1,x)<0:
                    raise ValueError('negative')
            with self.assertRaises(ValueError):
                h.run(body, seed=0, database=None, test_cases=2)
            self.assertEqual(math.copysign(1,seen[-1]),-1)
            self.assertEqual(seen[-1], 0 if signed else -1)
            signed = False
            seen.clear()
            with self.assertRaises(h.DidNotReproduce if blob.endswith('AIA=') else ValueError):
                h.run(body, seed=0, database=None, test_cases=2, reproduce_blob=blob)
            self.assertEqual(len(seen), 4 if blob.endswith('AIA=') else 1)
