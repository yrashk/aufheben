import json
from pathlib import Path
import unittest

from conformance import compare
import float_copy as law

EXACT = {'go','java','racket','typescript'}
ERRORS = {'c','cobol','ada','pascal','fortran'}
DIVERGED = {'python','python-frontend','cpp','cpp-adapted','lua'}


def histories():
    for suffix,seed in [('',1593101),('-fresh',1593259)]:
        report = json.loads(Path(f'reports/float-copy{suffix}.json').read_text())
        rows,cases,digest = law.campaign(seed)
        if (rows,digest,seed) != (report['examples'],report['sha256'],report['seed']):
            raise ValueError('float copy input drift')
        updated = json.loads(Path(f'reports/float-copy-repaired{suffix}.json').read_text())
        for field in ('seed','examples','sha256','hegeltest','libhegel'):
            if updated[field] != report[field]:
                raise ValueError('different replay cohort',field)
        expected = report['workers'].copy()
        for name in DIVERGED:
            expected[name] = {step:{'counts':{'exact':12}} for step in expected[name]}
        if updated['workers'] != expected:
            raise ValueError('unexpected copy results')
        yield report,cases


class FloatCopy(unittest.TestCase):
    def test_reports(self):
        for report,cases in histories():
            groups = report['workers']
            self.assertEqual(set(groups),EXACT | ERRORS | DIVERGED | {'kotlin'})
            self.assertEqual(len(cases),12)
            for worker,steps in groups.items():
                self.assertEqual(list(steps),[k for k,_,_ in cases[0]])
                for step,g in steps.items():
                    self.assertEqual(sum(g['counts'].values()),12)
                    if '-' in step:
                        self.assertEqual(g['counts'],{'replay:error' if worker in ERRORS else 'exact':12})
                    elif worker in EXACT:
                        self.assertEqual(g['counts'],{'exact':12})
                    elif worker in ERRORS or worker == 'kotlin':
                        self.assertEqual(g['counts'],{'worker':12})
            for worker in DIVERGED:
                step = 'split' if worker == 'lua' else 'copy'
                diff = groups[worker][step]['first']['difference']
                self.assertEqual((diff['category'],diff['call']),
                                 ('generate:.choice_nodes',11 if worker == 'python' else 10))

    def test_rounded_cache_mutation(self):
        steps = {k:(r,e) for k,r,e in law.probes(0,0,False,0,12)}
        expected = steps['copy'][1]
        a,b = [steps[side+'-hidden'] for side in ('first','second')]
        self.assertNotEqual(a[0]['blob'],b[0]['blob'])
        self.assertEqual(a[1]['trace'][0]['draws'],b[1]['trace'][0]['draws'])
        for side in ('first','second'):
            self.assertEqual(len({steps[side+'-'+k][0]['blob'] for k in ('hidden','visible','changed')}),1)
        mutated = json.loads(json.dumps(expected))
        mutated['trace'][11] = mutated['trace'][10]
        diff = compare(expected,mutated)
        self.assertEqual((diff['call'],diff['field']),(11,'.choice_nodes[0].value'))
