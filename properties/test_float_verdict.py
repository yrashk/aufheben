import copy
import json
from pathlib import Path
import unittest

from conformance import compare
import float_verdict as law

STEPS = 'floor exclude widen cancel endpoint zero strict unordered'.split()
EXACT = {'python','python-frontend','lua'}
IGNORED = {'java','go','typescript','cpp-adapted','racket'}
ERRORS = {'c','cpp','cobol','kotlin','fortran','ada','pascal'}


class FloatVerdict(unittest.TestCase):
    def test_reports(self):
        for suffix, seed in [('',1588101),('-fresh',1588259)]:
            rows, cases, digest = law.campaign(seed)
            report = json.loads(Path(f'reports/float-verdict{suffix}.json').read_text())
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            self.assertEqual(len(cases),12)
            self.assertEqual({r['width'] for r in rows},{32,64})
            self.assertEqual({r['negative'] for r in rows},{True,False})
            self.assertEqual(set(report['workers']), EXACT | IGNORED | ERRORS)
            for worker, groups in report['workers'].items():
                self.assertEqual(list(groups), STEPS)
                for step, group in groups.items():
                    category = 'exact'
                    if worker in ERRORS:
                        category = 'replay:error'
                    elif worker in IGNORED and step not in ('floor','cancel','zero'):
                        category = 'replay:event'
                    self.assertEqual(group['counts'], {category:12}, (worker,step))

    def test_signed_and_unordered(self):
        runs = {k:v for k,_,v in law.probes(128,0,1,True,32)}
        self.assertEqual(runs['floor']['result']['blob'],'AAEAAAACAAAAAAAA8Ec=')
        self.assertEqual(runs['zero']['result']['blob'],'AAEAAAACAAAAAAAAAIA=')
        self.assertEqual(runs['cancel']['trace'][0]['draws'],[['f64','0000000000000000']])
        for name in STEPS:
            original = runs[name]
            altered = copy.deepcopy(original)
            event = altered['trace'][0]
            event['verdict'] = 'pass' if event['verdict']=='fail' else 'fail'
            self.assertTrue(compare(original,altered))
