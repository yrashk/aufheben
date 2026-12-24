import copy
import json
from pathlib import Path
import unittest

from conformance import compare
from check_float_verdict import prior
from affine_history import measure
import float_midpoint as law

STEPS = 'even even-widen even-restore odd odd-widen odd-restore search'.split()


class Midpoint(unittest.TestCase):
    def test_reports(self):
        ignored = {'racket','typescript','cpp-adapted'}
        replay = ignored | {'java','go','python','python-frontend'}
        for suffix, seed in [('',1587101),('-fresh',1587259)]:
            rows, cases, digest = law.campaign(seed)
            report = json.loads(Path(f'reports/float-midpoint{suffix}.json').read_text())
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            report = prior(self, 'float-midpoint', suffix, report, cases)
            previous = json.loads(Path(f'reports/python-shrink-before/float-midpoint{suffix}.json').read_text())
            for field in ('seed','examples','sha256','hegeltest','libhegel'):
                self.assertEqual(previous[field], report[field])
            workers = previous['workers'].copy()
            for name, script in [('python','worker'),('python-frontend','frontend_worker')]:
                workers[name] = {step:{'counts':{'exact':12}} for step in STEPS}
                live = measure(f'python -S ../implementations/python/{script}.py', cases)
                self.assertEqual(live, workers[name])
            self.assertEqual(report['workers'], workers)
            report = previous
            self.assertEqual(set(report['workers']), replay | {'lua','ada','c','cpp','kotlin','fortran','pascal','cobol'})
            ties = sum(row['exponent']==24 for row in rows)
            passes = sum(case[-1][2]['result']['status']=='pass' for case in cases)
            for worker, groups in report['workers'].items():
                self.assertEqual(list(groups), STEPS)
                for step, group in groups.items():
                    category = 'generate:.verdict' if worker in ignored else 'worker'
                    expected = {category:12}
                    if '-' in step:
                        expected = {'replay:error':12}
                        if worker in replay:
                            hits = 12 if step.endswith('restore') else ties if step=='odd-widen' else 0
                            expected = {k:n for k,n in [('exact',hits),('replay:event',12-hits)] if n}
                    elif step=='search' and passes and worker in ignored | {'python','python-frontend'}:
                        expected = {'exact':passes,category:12-passes}
                    if worker == 'lua':
                        expected = {'exact':12}
                    self.assertEqual(group['counts'], expected, (worker,step))

    def test_rounding_and_replay(self):
        runs = {k:v for k,_,v in law.probes(24,1,3,0)}
        for name, blob, verdict in [('even','AAEAAAACAAAAMAAAcEE=','pass'),
                                    ('odd','AAEAAAACAAAAIAAAcEE=','fail')]:
            self.assertEqual(runs[name]['result']['blob'],blob)
            self.assertEqual(runs[name+'-widen']['trace'][0]['verdict'],verdict)
            self.assertEqual(runs[name+'-restore']['trace'][0]['verdict'],'fail')
        for step in ['even','even-widen']:
            altered = copy.deepcopy(runs[step])
            if step == 'even':
                altered['trace'][-1]['choice_nodes'][0]['value'] = 16777220.
            else:
                altered['trace'][0]['verdict'] = 'fail'
            self.assertTrue(compare(runs[step], altered))
