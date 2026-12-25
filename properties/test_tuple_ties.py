"""Guard the typed-slot controls and their separate replay outcomes."""
import json
from pathlib import Path
import unittest
from unittest.mock import patch

from affine_history import check_step
import tuple_ties as law
from test_mixed_order import EXACT, UNSUPPORTED


class TupleTies(unittest.TestCase):
    def test_reports(self):
        for seed,suffix in [(1606101,''),(1606259,'-fresh')]:
            rows,cases,digest = law.campaign(seed)
            report = json.loads(Path(f'reports/tuple-ties{suffix}.json').read_text())
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            for key in ('compressed','tail'):
                self.assertEqual({r[key] for r in rows},{True,False})
            self.assertEqual({r['depth'] for r in rows},{0,1,2})
            self.assertEqual(set(report['workers']),EXACT | UNSUPPORTED | {'lua','kotlin'})
            for worker,groups in report['workers'].items():
                self.assertEqual(list(groups),law.STEPS)
                for step,row in groups.items():
                    error = 'control:replay:error' if step=='swap' else 'replay:error'
                    category = error if worker in UNSUPPORTED else 'exact'
                    self.assertEqual(row['counts'],{category:12},(worker,step))
            for history in cases:
                self.assertEqual([n for n,_,_ in history],law.STEPS)
                self.assertEqual(len({req['blob'] for _,req,_ in history}),1)
                self.assertEqual(history[-1][2]['control'],history[0][1:])

    def test_mutants(self):
        steps = {n:(q,r) for n,q,r in law.probes(0,True,0,False,1)}
        req,result = steps['tie']
        self.assertEqual(req['blob'],'AAQAAAACAAAAEAAA8D8ACgEAAAAAAgAAAAAAAACAAQE=')
        ok = dict(event=result['trace'][0],**result['result'])
        error = dict(error='wrong slot')
        for answers,category in [([ok,ok],'accepted-stale'),([ok,error,error],'retry:replay:error'),
                                 ([error,error],'control:replay:error')]:
            with patch('affine_history.request',side_effect=answers):
                self.assertEqual(check_step(None,*steps['swap'])['category'],category)
        for step in ('flip','prefix','widen'):
            with patch('affine_history.request',return_value=ok):
                self.assertIsNotNone(check_step(None,*steps[step]))

    def test_c_reruns(self):
        for slug in ('float-product','float-product-search','mixed-order','tuple-ties'):
            for suffix in ('','-fresh'):
                name = f'{slug}{suffix}.json'
                before = json.loads(Path('reports',name).read_text())
                after = json.loads(Path('reports','c-'+name).read_text())
                for key in ('seed','examples','hegeltest','libhegel','sha256'):
                    self.assertEqual(before[key],after[key],(name,key))
                self.assertEqual(set(after['workers']),{'c'})
                self.assertEqual(after['workers']['c'],before['workers']['python'],name)
                for group in before['workers']['c'].values():
                    self.assertNotIn('exact',group['counts'])
