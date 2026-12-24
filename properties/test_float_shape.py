import json
from pathlib import Path
import unittest

import float_shape as law

STEPS = [f'{shape}-{step}' for shape in ('scalar','wrapped')
         for step in 'closed open invalid widen retarget equal neighbour'.split()]
SUPPORTED = {'python','python-frontend','typescript','racket','cpp','cpp-adapted','go','java','lua'}
ERRORS = {'ada','pascal','c','cobol','kotlin','fortran'}


def baseline(worker, name):
    shape, step = name.split('-')
    if worker in ERRORS or (worker=='cpp' and shape=='scalar'):
        return 'control:replay:error' if step in ('open','invalid') else 'replay:error'
    if step=='invalid' and worker not in {'lua','typescript','python-frontend'}:
        return 'accepted-invalid'
    if step in ('equal','neighbour') and (worker=='lua' or
            (shape=='scalar' and worker in {'cpp-adapted','java','go'})):
        return 'replay:error'
    return 'exact'


class FloatShape(unittest.TestCase):
    def test_reports(self):
        seen = set()
        for suffix, seed in [('',1590101),('-fresh',1590259)]:
            rows, cases, digest = law.campaign(seed)
            seen.update(json.dumps(row,sort_keys=True) for row in rows)
            report = json.loads(Path(f'reports/float-shape{suffix}.json').read_text())
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            self.assertEqual(len(cases),12)
            self.assertEqual({r['width'] for r in rows},{32,64})
            self.assertEqual({r['suffix'] for r in rows},{True,False})
            self.assertEqual(set(report['workers']),SUPPORTED | ERRORS)
            before = json.loads(Path(f'reports/float-shape-before/float-shape{suffix}.json').read_text())
            for field in ('seed','examples','sha256','hegeltest','libhegel'):
                self.assertEqual(before[field],report[field])
            workers = before['workers'].copy()
            for name in SUPPORTED:
                workers[name] = {step:{'counts':{'exact':12}} for step in STEPS}
            self.assertEqual(report['workers'],workers)
            for worker, groups in before['workers'].items():
                self.assertEqual(list(groups),STEPS)
                for name, group in groups.items():
                    self.assertEqual(group['counts'],{baseline(worker,name):12}, (worker,name))
        self.assertEqual(len(seen),23)

    def test_consumed_and_compared(self):
        steps = {name:(req,exp) for name,req,exp in law.probes(0,False,1,True,True,32)}
        for shape in ('scalar','wrapped'):
            req, exp = steps[shape+'-closed']
            self.assertNotEqual(req['blob'],exp['result']['blob'])
            self.assertEqual(exp['result']['blob'],'AAEAAAAC////HwAA8D8=')
            self.assertEqual(steps[shape+'-widen'][1]['trace'][0]['verdict'],'pass')
            self.assertEqual(steps[shape+'-retarget'][1]['trace'][0]['verdict'],'fail')
        # A lossy conversion makes the two singleton windows indistinguishable.
        a,b = [int(steps['scalar-'+k][0]['program']['fail_at'][1]) for k in ('equal','neighbour')]
        self.assertEqual(b,a+1)
        self.assertEqual(float(a),float(b))
        self.assertEqual([steps['scalar-'+k][1]['trace'][0]['verdict'] for k in ('equal','neighbour')],
                         ['fail','pass'])


class SignedOverflow(unittest.TestCase):
    def test_scores_and_reach(self):
        import float_overflow
        steps = {f'{sign}{width}-{delta}' for sign in ('negative','positive')
                 for width in (32,64) for delta in ('below','equal','above')}
        coverage = set()
        for suffix,seed in [('',1591101),('-fresh',1591259)]:
            rows, cases, digest = float_overflow.campaign(seed)
            report = json.loads(Path(f'reports/float-overflow{suffix}.json').read_text())
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            self.assertEqual(len(rows),12)
            self.assertEqual(set(report['workers']),SUPPORTED | ERRORS)
            for worker, groups in report['workers'].items():
                category = 'exact' if worker in SUPPORTED else 'replay:error'
                self.assertEqual({k:g['counts'] for k,g in groups.items()},
                                 {k:{category:12} for k in steps})
            for row, history in zip(rows,cases,strict=True):
                coverage.add((row['full'],bool(row['depth'])))
                self.assertEqual({k for k,_,_ in history},steps)
                self.assertEqual(len({r['blob'] for _,r,_ in history}),2)
                for name,req,expected in history:
                    self.assertNotIn('fail_through',req['program'])
                    self.assertEqual(req['blob'] != expected['result']['blob'],row['suffix'])
                    event, = expected['trace']
                    self.assertEqual(event['verdict'],'pass' if name.endswith('above') else 'fail')
        self.assertEqual(len(coverage),4)

    def test_signed_witnesses(self):
        import float_overflow
        for exponent, full, projected in [(1023,True,'47efffffe0000000'),(128,False,'c7efffffe0000000')]:
            checks = {k:(r,e) for k,r,e in float_overflow.probes(exponent,full,True,0,False,False)}
            if full:
                self.assertEqual(checks['negative32-equal'][0]['blob'],'AAEAAAAC////////7/8=')
            for sign in ('negative','positive'):
                req, exp = checks[sign+'32-equal']
                self.assertEqual(exp['trace'][0]['draws'],[['f64',projected]])
                self.assertEqual(checks[sign+'64-equal'][0]['blob'],req['blob'])
                for width in ('32','64'):
                    thresholds = [int(checks[sign+width+'-'+s][0]['program']['fail_at'][1])
                                  for s in ('below','equal','above')]
                    self.assertEqual(thresholds,list(range(thresholds[0],thresholds[0]+3)))
                    self.assertEqual(len(set(map(float,thresholds))),1)


class InteriorOverflow(unittest.TestCase):
    def test_reports(self):
        import float_thirds as law
        steps = {f'{side}-{name}' for side in ('one','two')
                 for name in 'left zero alias miss right exact next inward outward'.split()}
        for suffix,seed in [('',1592101),('-fresh',1592259)]:
            rows,cases,digest = law.campaign(seed)
            report = json.loads(Path(f'reports/float-thirds{suffix}.json').read_text())
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            self.assertEqual(len(rows),12)
            self.assertEqual({r['depth'] for r in rows},{0,1,2,3})
            self.assertEqual(set(report['workers']),SUPPORTED | ERRORS)
            for worker,groups in report['workers'].items():
                category = 'exact' if worker in SUPPORTED else 'replay:error'
                self.assertEqual({k:g['counts'] for k,g in groups.items()},
                                 {k:{category:12} for k in steps})
            for row,history in zip(rows,cases,strict=True):
                batch = {k:(r,e) for k,r,e in history}
                self.assertEqual(set(batch),steps)
                self.assertEqual(len({r['blob'] for _,r,_ in history}),6)
                for side in ('one-','two-'):
                    req,exp = batch[side+'zero']
                    alias,other = batch[side+'alias']
                    self.assertNotEqual(req['program'],alias['program'])
                    self.assertEqual(exp,other)
                    self.assertEqual(req['blob'] != exp['result']['blob'],row['suffix'])
                    for name in ('alias','miss','inward','outward'):
                        self.assertEqual(batch[side+name][0]['blob'],req['blob'])

    def test_asymmetric_steps(self):
        import float_thirds as law
        checks = {n:e['trace'][0] for n,_,e in law.probes(128,False,0,False,False)}
        for side,bits,verdict in [('one-','44b4000000000000','fail'),('two-','44b0000000000000','pass')]:
            self.assertEqual(checks[side+'right']['draws'],[['f64',bits]])
            self.assertEqual(checks[side+'right']['verdict'],verdict)
            self.assertEqual(checks[side+'zero']['draws'],[['f64','0000000000000000']])
            self.assertEqual(checks[side+'left']['draws'],[['f64','c4b8000000000000']])
            self.assertEqual(checks[side+'next']['verdict'],'pass')
