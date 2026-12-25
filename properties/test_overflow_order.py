"""Pin the switch between ordinary rounding and fraction remapping."""
import json
from pathlib import Path
import unittest

import overflow_order as law
from recheck import replay_difference
from test_mixed_order import EXACT, UNSUPPORTED


class OverflowOrder(unittest.TestCase):
    def test_reports(self):
        for seed,suffix in [(1607101,''),(1607259,'-fresh')]:
            rows,cases,digest = law.campaign(seed)
            report = json.loads(Path(f'reports/overflow-order{suffix}.json').read_text())
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            self.assertEqual({r['depth'] for r in rows},{0,1,2})
            self.assertEqual({r['tail'] for r in rows},{True,False})
            self.assertEqual(set(report['workers']),EXACT | UNSUPPORTED | {'kotlin','lua'})
            for worker,groups in report['workers'].items():
                self.assertEqual(list(groups),law.STEPS)
                for step,row in groups.items():
                    error = 'control:replay:error' if step=='stale' else 'replay:error'
                    category = error if worker in UNSUPPORTED else 'exact'
                    self.assertEqual(row['counts'],{category:12},(worker,step))
            for history in cases:
                self.assertEqual([n for n,_,_ in history],law.STEPS)
                self.assertEqual(len({req['blob'] for _,req,_ in history}),1)
                self.assertEqual(history[-1][2]['control'],history[-2][1:])
                self.assertEqual(history[-3][2],history[-2][2])

    def test_boundary_mutants(self):
        steps = {n:(q,r) for n,q,r in law.probes(1,0,0,True)}
        req,run = steps['tie']
        self.assertEqual(req['blob'],'AAMAAAAC////7///70cCAAAA8P//70cBAQ==')
        event = run['trace'][0]
        # Saturating the second draw or remapping the first destroys the tie.
        a,b,tail = event['draws'][0]
        self.assertNotEqual(a,b)
        for value in ([a,a,tail],[b,b,tail]):
            bad = dict(event=dict(event,draws=[value]),**run['result'])
            self.assertEqual(replay_difference(run,bad,exact_blob=True)['category'],'replay:event')
        bad = dict(event=event,**run['result'])
        self.assertEqual(replay_difference(steps['flip'][1],bad,exact_blob=True)['field'],'.verdict')
