"""Account separately for dynamic bounds, stale tapes and the retained inputs."""
import hashlib
import json
import os
import unittest

import dependent_history
import dependent_public
from affine_history import measure, ref
from dependent_switch import campaign
from recheck import cases, restore_seed
from test_masked_distance import PATHS
from test_wide_replay import DIRECTORY, report


STEPS = 'before_copy copy filtered original reverse repair collapsed'.split()
FIXED = {'cpp','cpp-adapted','kotlin'}
FULL = {'python','python-frontend','c','racket'}


def key(q):
    return json.dumps(ref.encode(q), sort_keys=True)


def expected(path, step, edge):
    n = 3 if edge else 8
    generation = step in STEPS[:3]
    error = 'worker' if generation else 'replay:error'
    if path in FULL:
        return {'exact':n}
    if edge and path in ('lua','kotlin'):
        return {'exact':1,error:2}
    if step in STEPS[:2]:
        if path in ('cpp','cpp-adapted'):
            return {'exact':8}
        if path in ('ada','pascal','fortran'):
            count = 2 if path == 'pascal' else 4
            return {'exact':count,'worker':8-count}
    if step == 'filtered':
        if path == 'cpp-adapted':
            return {'generate:.verdict':n}
        if path in ('ada','pascal'):
            count = 2 if edge or path == 'pascal' else 4
            return {'generate:.verdict':count,'worker':n-count}
    return {error:n}


class DynamicWidth(unittest.TestCase):
    def test_histories(self):
        worker_inputs, public_inputs, parent_inputs = set(), set(), set()
        for seed,suffix in [(1513101,''),(1513257,'-fresh'),(0,'-edge')]:
            rows, histories, digest = campaign(seed)
            steps = STEPS if seed else ['filtered','original','repair']
            n = 8 if seed else 3
            self.assertEqual(len(rows), n)
            for history in histories:
                self.assertEqual([s for s,*_ in history],steps)
                worker_inputs.update(key(q) for _,q,_ in history)
            for stage in ('-before',''):
                data = report('dependent-switch'+stage+suffix)
                self.assertEqual((data['seed'],data['examples'],data['sha256']), (seed,rows,digest))
                self.assertEqual(set(data['workers']), PATHS)
                for path,groups in data['workers'].items():
                    self.assertEqual(set(groups),set(steps))
                    for name,g in groups.items():
                        counts = {'exact':n} if not stage and path in FIXED else expected(path,name,not seed)
                        self.assertEqual(g['counts'],counts,(path,stage,name,seed))
                        self.assertEqual('first' in g, counts != {'exact':n})
            for path in FIXED:
                if cmd := os.environ.get(path.upper().replace('-','_')+'_WORKER'):
                    self.assertEqual(measure(cmd,histories),data['workers'][path])
            public_inputs.update(key(q) for _,q,_ in dependent_public.requests(seed,True))
            public = dependent_public.run(seed,switch=True)
            self.assertEqual(public,report('dependent-switch-public'+suffix))
            self.assertEqual(public['subsets'],{s:dict(exact=n,total=n) for s in steps+(['stale'] if seed else [])})
        for seed,suffix in [(1479001,''),(1479137,'-fresh')]:
            rows,histories,digest = dependent_history.campaign(seed)
            parent_inputs.update(key(q) for h in histories for _,q,_ in h)
            data = report('retained-dependent-history'+suffix)
            self.assertEqual((data['seed'],data['examples'],data['sha256']), (seed,rows,digest))
            self.assertEqual(set(data['workers']), FIXED)
            for groups in data['workers'].values():
                self.assertEqual({s:g['counts'] for s,g in groups.items()}, {s:{'exact':10} for s in STEPS})
        self.assertEqual((len(worker_inputs),len(parent_inputs),len(public_inputs)),(121,133,137))
        self.assertFalse(worker_inputs & parent_inputs)
        self.assertTrue(worker_inputs <= public_inputs)

    def test_mutations(self):
        data = report('dependent-switch-control')
        self.assertEqual(data['sha256'],report('dependent-switch')['sha256'])
        for step in STEPS:
            groups = data['workers']
            category = 'generate:.verdict' if step == 'filtered' else 'exact'
            self.assertEqual(groups['filter'][step]['counts'], {category:8})
            category = 'generate:.choice_nodes' if step in STEPS[:3] else (
                'replay:event' if step == 'collapsed' else 'exact')
            self.assertEqual(groups['bounds'][step]['counts'], {category:8})

    def test_rechecks(self):
        data = report('dependent-switch-same')
        self.assertEqual(set(data['workers']), FIXED)
        self.assertEqual(set(data['sources']),set(report('dependent-history-recheck')['sources'])
                         | {'dependent-switch-streams.json'})
        distinct = set()
        for name,source in data['sources'].items():
            raw = (DIRECTORY/name).read_bytes()
            self.assertEqual(hashlib.sha256(raw).hexdigest(),source['sha256'])
            batch = json.loads(raw)
            if name.startswith('dependent-switch'):
                self.assertEqual(batch['seed'],1513423)
                self.assertEqual(len(batch['batches']),6)
                for family in batch['batches']:
                    self.assertEqual((family['failures'],len(family['inputs'])),(0,32))
                    self.assertGreater(len({q['budget'] for q in family['inputs']}),1)
            qs = [dict(restore_seed(q),budget=q.get('budget',ref.OPTIONS['test_cases']))
                  for _,q in cases(batch,None)]
            self.assertEqual(len(qs),source['count'])
            distinct.update(map(key,qs))
            for results in data['workers'].values():
                self.assertEqual(results[name],dict(errors=0,differences=0,matched=len(qs)))
        self.assertEqual(len(distinct),663)
