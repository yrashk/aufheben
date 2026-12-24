"""The budget changes the schedule, not the first sampled odd value."""
import hashlib
import json
import os
import unittest

import dependent_public
from affine_history import measure
from dependent_round import campaign
from test_dependent_switch import key
from test_masked_distance import PATHS
from test_wide_replay import DIRECTORY, report
from recheck import cases, restore_seed, ref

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
            after = report('dependent-round'+suffix)
            for k in ('seed','sha256','examples','hegeltest','libhegel'):
                self.assertEqual(before[k],after[k])
            self.assertEqual(set(after['workers']),PATHS)
            for path,groups in after['workers'].items():
                if path=='lua':
                    self.assertEqual(groups,{s:dict(counts={'exact':n}) for s in STEPS})
                else:
                    self.assertEqual(groups,before['workers'][path])
            if cmd := os.getenv('LUA_WORKER'):
                self.assertEqual(measure(cmd,histories),{s:dict(counts={'exact':n}) for s in STEPS})
        self.assertEqual(len(distinct),50)

    def test_differential(self):
        source = 'dependent-width-streams.json'
        before,after = report('dependent-width-same'),report('dependent-round-same')
        self.assertEqual(before['sources'],after['sources'])
        self.assertEqual(set(after['sources']),set(report('dependent-failure-same')['sources'])|{source})
        inputs = set()
        for name,meta in after['sources'].items():
            raw = (DIRECTORY/name).read_bytes()
            self.assertEqual(meta['sha256'],hashlib.sha256(raw).hexdigest())
            data = json.loads(raw)
            rows = [dict(restore_seed(q),budget=q.get('budget',ref.OPTIONS['test_cases']))
                    for _,q in cases(data,None)]
            self.assertEqual(len(rows),meta['count'])
            inputs.update(map(key,rows))
            if name!=source:
                self.assertEqual(before['workers']['lua'][name],after['workers']['lua'][name])
                continue
            self.assertEqual(data['seed'],1517423)
            for batch in data['batches']:
                self.assertEqual(len(batch['inputs']),12)
                self.assertGreater(len({q['budget'] for q in batch['inputs']}),1)
            span = next(b for b in data['batches'] if b['family']=='dependent-span')
            witness, = [f for f in span['findings'] if f['difference']['category']=='generate:.choice_nodes']
            self.assertEqual(witness['reduced']['seed'],7531385872564201196)
            self.assertEqual(witness['difference']['rust'],8736909462214783)
            self.assertEqual(witness['difference']['candidate'],8736909462214784)
            for report_data,diffs in [(before,2),(after,0)]:
                result = report_data['workers']['lua'][name]
                self.assertEqual((result['matched'],result['errors'],result['differences']),(52-diffs,24,diffs))
        self.assertEqual(len(inputs),1121)
        self.assertEqual(sum(r['matched'] for r in after['workers']['lua'].values()),741)
