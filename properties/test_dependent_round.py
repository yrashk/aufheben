"""The budget changes the schedule, not the first sampled odd value."""
import os
import unittest

import dependent_public
from affine_history import measure
from dependent_round import campaign
from test_dependent_switch import key
from test_masked_distance import PATHS
from test_wide_replay import report

STEPS = ['single','scheduled','filtered','replay','repair']
BATCHES = [(0,'-edge'),(1518101,''),(1518257,'-fresh')]


class Round(unittest.TestCase):
    def test_rounding(self):
        distinct = set()
        for seed,suffix in BATCHES:
            rows,histories,digest = campaign(seed)
            n = 4 if seed else 2
            self.assertEqual([row['sign'] for row in rows],[1,-1]*(n//2))
            for h in histories:
                self.assertEqual([s for s,*_ in h],STEPS)
                distinct.update(key(q) for _,q,_ in h)
                first = h[0][2]['trace'][0]
                self.assertEqual(first,h[1][2]['trace'][1])
                self.assertEqual(dict(first,verdict='reject'),h[2][2]['trace'][1])
                x = first['draws'][2]
                self.assertEqual(x%2,1)
                self.assertEqual(int(abs(x)+0.5),abs(x)+1)
                self.assertEqual(h[3][1]['blob'],h[4][1]['blob'])
                self.assertEqual(h[3][1]['program']['fail_at'],x)
                self.assertEqual(h[4][1]['program']['fail_at'],x+1)
            public = dependent_public.run(seed,rounding=True)
            self.assertEqual(public,report('dependent-round-public'+suffix))
            self.assertEqual(public['subsets'],{s:dict(exact=n,total=n) for s in STEPS})
            before = report('dependent-round-before'+suffix)
            self.assertEqual((before['examples'],before['seed'],before['sha256']),(rows,seed,digest))
            self.assertEqual(set(before['workers']),PATHS)
            for path,groups in before['workers'].items():
                self.assertEqual(set(groups),set(STEPS))
                for s,g in groups.items():
                    expected = {'exact':n}
                    if path=='lua' and s in STEPS[:3]:
                        expected = {'generate:.choice_nodes':n}
                        if s=='single' and seed==1518257:
                            expected = {'generate:.choice_nodes':3,'exact':1}
                    if path=='cobol':
                        expected = {'worker' if s in STEPS[:3] else 'replay:error':n}
                    self.assertEqual(g['counts'],expected)
            if cmd := os.getenv('LUA_WORKER'):
                self.assertEqual(measure(cmd,histories),{s:dict(counts={'exact':n}) for s in STEPS})
        self.assertEqual(len(distinct),50)
