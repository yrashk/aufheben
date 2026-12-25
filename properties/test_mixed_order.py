"""Rebuild the mixed tuple oracle and check each archived path independently."""
import json
from pathlib import Path
import unittest

import mixed_order as law
from mixed_campaign import payload
from recheck import replay_difference

EXACT = {'racket','python','python-frontend','java','go','typescript','cpp','cpp-adapted'}
UNSUPPORTED = {'c','fortran','cobol','ada','pascal'}


class MixedOrder(unittest.TestCase):
    def test_reports(self):
        for seed,suffix in [(1605101,''),(1605259,'-fresh')]:
            rows,cases,digest = law.campaign(seed)
            report = json.loads(Path(f'reports/mixed-order{suffix}.json').read_text())
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            self.assertEqual({r['depth'] for r in rows},{0,1,2})
            self.assertEqual({r['width'] for r in rows},{32,64})
            for key in ('compressed','negative','sign'):
                self.assertEqual({r[key] for r in rows},{True,False})
            self.assertEqual(set(report['workers']),EXACT | UNSUPPORTED | {'lua','kotlin'})
            before = json.loads(Path(f'reports/mixed-order-before{suffix}.json').read_text())
            for key in ('examples','seed','hegeltest','libhegel','sha256'):
                self.assertEqual(before[key],report[key])
            self.assertEqual(set(before['workers']),set(report['workers']))
            for worker,groups in before['workers'].items():
                current = report['workers'][worker]
                if worker in ('lua','kotlin'):
                    self.assertEqual(list(current),law.STEPS)
                    for step in law.STEPS:
                        self.assertEqual(current[step],{'counts':{'exact':12}},(worker,step))
                else:
                    self.assertEqual(groups,current,worker)
                self.assertEqual(list(groups),law.STEPS)
                for step,r in groups.items():
                    exact = 12 if worker in EXACT else 0
                    if worker=='kotlin' and step=='integer':
                        exact = 12
                    if worker=='lua':
                        exact = 12 if step in ('integer','fraction','negative-fraction') else 3
                    self.assertEqual(r['counts'],{k:v for k,v in
                        [('exact',exact),('replay:error',12-exact)] if v},(worker,step))
                    if worker in UNSUPPORTED:
                        self.assertIn('unsupported',r['first']['difference']['error'].lower())
            for history in cases:
                self.assertEqual([n for n,_,_ in history],law.STEPS)
                for _,req,run in history:
                    self.assertEqual(payload(req['blob']),payload(run['result']['blob']))

    def test_precision_mutations(self):
        steps = {n:(req,out) for n,req,out in law.probes(65,False,False,0,0,False,32)}
        req,run = steps['lower']
        self.assertEqual(req['blob'],'AAIAAAAACgkAAAABAAAAAAAAAAICAAAAAAAA+H8=')
        self.assertEqual(req['blob'],steps['integer'][0]['blob'])
        n = 2**65
        self.assertEqual(float(n+1),float(n))
        self.assertNotEqual(int(float(n)),int('36893488147419103000'))
        # Rounding the draw, truncating fractional bounds or treating NaN
        # as equal changes the verdict without changing the choice tape.
        for step,wrong in [('lower','pass'),('upper','pass'),('tied','fail'),
                           ('tied-upper','fail'),('fraction','pass'),('negative-fraction','pass')]:
            _,expected = steps[step]
            bad = dict(event=dict(expected['trace'][0],verdict=wrong),**expected['result'])
            self.assertEqual(replay_difference(expected,bad,exact_blob=True)['field'],'.verdict')
        bad = dict(event=run['trace'][0],blob=steps['tied'][1]['result']['blob'])
        self.assertEqual(replay_difference(run,bad,exact_blob=True)['category'],'replay:tape')
