"""Subnormal stream controls and reproducible path scores."""
import json
from pathlib import Path
import unittest

from float_stream import sample
from recheck import replay_difference
import subnormal_stream as law
from test_mixed_order import EXACT, UNSUPPORTED


class SubnormalStream(unittest.TestCase):
    def test_reports(self):
        for seed,suffix in [(1608101,''),(1608259,'-fresh')]:
            rows,cases,digest = law.campaign(seed)
            report = json.loads(Path(f'reports/subnormal-stream{suffix}.json').read_text())
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            self.assertEqual({r['negative'] for r in rows},{True,False})
            self.assertEqual({r['budget'] for r in rows},{3,9,10,11,32})
            self.assertEqual(set(report['workers']),EXACT | UNSUPPORTED | {'lua','kotlin'})
            for worker,groups in report['workers'].items():
                self.assertEqual(list(groups),law.STEPS)
                for step,row in groups.items():
                    replay = step in law.STEPS[4:]
                    error = 'control:replay:error' if step=='tighten' else 'replay:error'
                    category = 'exact'
                    if worker in UNSUPPORTED and not (worker=='c' and replay):
                        category = error if replay else 'worker'
                    self.assertEqual(row['counts'],{category:12},(worker,step))
            for history in cases:
                self.assertEqual([n for n,_,_ in history],law.STEPS)
                self.assertEqual(len({req['blob'] for _,req,_ in history[4:]}),1)

    def test_raw_projection_and_retarget(self):
        steps = {n:(q,r) for n,q,r in law.probes(1,True,9,3,0)}
        req,run = steps['narrow']
        self.assertEqual(req['blob'],'AAMAAAACYZvQJJGGorYACgEAAAAGAQE=')
        event = run['trace'][0]
        self.assertEqual(event['draws'],[[['f64','b6a0000000000000'],6,True]])
        raw = steps['reveal'][1]['trace'][0]
        self.assertEqual(raw['draws'],[[['f64','b6a2869124d09b61'],6,True]])
        wrong = dict(event=dict(raw,verdict='fail'),blob=req['blob'])
        self.assertEqual(replay_difference(run,wrong,exact_blob=True)['category'],'replay:event')
        self.assertEqual(replay_difference(steps['reveal'][1],wrong,exact_blob=True)['field'],'.verdict')

    def test_signed_zero_and_category_fallback(self):
        tiny = 2.**-149
        _,_,zero = sample('zero',32,-tiny,-0.,100,0,3)
        self.assertEqual(zero['trace'][0]['draws'][0][0],['f64','8000000000000000'])
        runs = [sample('suffix',w,-2*tiny,-tiny,100,44,3)[2]['trace'] for w in (32,64)]
        for trace,suffix in zip(runs,([90,False],[28,True])):
            self.assertEqual([e['draws'][0][1:] for e in trace],[[0,False],suffix,[84,True]])
            self.assertEqual([e['choice_nodes'][0]['value'] for e in trace],[-2*tiny]*3)
