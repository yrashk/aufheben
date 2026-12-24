"""Dependent health and exhaustion with retained copy and replay witnesses."""
import hashlib
import json
import os
import shlex
import subprocess
import unittest

import dependent_public
from affine_history import measure, ref, request
from dependent_health import campaign
from recheck import cases, restore_seed
from test_dependent_switch import key
from test_masked_distance import PATHS
from test_wide_replay import DIRECTORY, report


UPDATED = {'ada', 'pascal'}
BATCHES = [(1514101, ''), (1514257, '-fresh'), (0, '-edge')]


class DependentHealth(unittest.TestCase):
    def test_budget(self):
        inputs = set()
        for seed,suffix in BATCHES:
            rows,histories,digest = campaign(seed)
            steps = ['suppressed','checked'] + (['nine','ten'] if seed else [])
            n = 6 if seed else 2
            self.assertEqual([r['mode'] for r in rows],
                             ['early','late']*3 if seed else ['none','partial'])
            for row,history in zip(rows,histories,strict=True):
                self.assertEqual([s for s,*_ in history],steps)
                inputs.update(key(q) for _,q,_ in history)
                full,checked = [r['trace'] for _,_,r in history[:2]]
                if row['mode']=='late':
                    self.assertEqual(full,checked)
                    self.assertGreaterEqual(sum(e['verdict']=='pass' for e in full[:59]),10)
                else:
                    self.assertEqual(sum(e['verdict']=='reject' for e in checked),50)
                    self.assertLess(len(checked),60)
                    self.assertLess(len(checked),len(full))
                if not seed:
                    self.assertEqual(len(full),459 if row['mode']=='none' else 560)
                else:
                    for passes,(_,_,run) in enumerate(history[2:],9):
                        self.assertEqual(sum(e['verdict']=='pass' for e in run['trace']),passes)
            public = dependent_public.run(seed,health=True)
            self.assertEqual(public,report('dependent-health-public'+suffix))
            self.assertEqual(public['subsets'],{s:dict(exact=n,total=n) for s in steps})
            for stage in ('-before',''):
                data = report('dependent-health'+stage+suffix)
                self.assertEqual((data['seed'],data['examples'],data['sha256']), (seed,rows,digest))
                self.assertEqual(set(data['workers']),PATHS)
                for path,groups in data['workers'].items():
                    counts = {'exact':n}
                    if path in UPDATED and stage:
                        counts = {'generate:.verdict':n}
                    elif path in ('fortran','cobol'):
                        counts = {'worker':n}
                    elif path=='lua' and seed:
                        counts = {'exact':4,'worker':2}
                    self.assertEqual({s:g['counts'] for s,g in groups.items()},{s:counts for s in steps})
            for path in UPDATED:
                if cmd := os.getenv(path.upper()+'_WORKER'):
                    self.assertEqual(measure(cmd,histories), data['workers'][path])
        self.assertEqual(len(inputs),52)

    def test_controls(self):
        for suffix in ('','-edge'):
            control = report('dependent-health-control'+suffix)
            self.assertEqual(control['sha256'],report('dependent-health'+suffix)['sha256'])
            def scores(worker):
                return {name:g['counts'] for name,g in control['workers'][worker].items()}
            late = 'length:rust:filter_too_much:candidate:filter_too_much'
            if suffix:
                self.assertEqual(scores('late'),dict(checked={late:2},suppressed={'exact':2}))
                self.assertEqual(scores('limit'),dict(checked={'exact':2},suppressed={'length':2}))
            else:
                short = dict(nine={'exact':6},ten={'exact':6})
                self.assertEqual(scores('late'),dict(short,checked={late:3,'exact':3},suppressed={'exact':6}))
                diff = 'generate:.choice_nodes'
                self.assertEqual(scores('donor'),dict(short,checked={diff:3,'exact':3},suppressed={diff:6}))

    def test_retained(self):
        for slug in ['dependent-switch','dependent-history']:
            for suffix in (['','-fresh','-edge'] if slug=='dependent-switch' else ['','-fresh']):
                old = report(slug+suffix)
                new = report('health-'+slug+suffix)
                for field in ('examples','seed','sha256','libhegel','hegeltest'):
                    self.assertEqual(old[field],new[field])
                self.assertEqual(set(new['workers']),UPDATED)
                original = old['workers']['c']
                for groups in new['workers'].values():
                    self.assertEqual(set(groups),set(original))
                    for step,g in groups.items():
                        n = original[step]['counts']['exact']
                        missing = (1 if suffix=='-edge' else 4) if (
                            slug=='dependent-switch' and step in ('before_copy','copy','filtered')) else 0
                        counts = {'exact':n-missing}
                        if missing:
                            counts['worker'] = missing
                        self.assertEqual(g['counts'],counts)

    def check_stale(self, variable):
        cmd = os.getenv(variable)
        if not cmd:
            self.skipTest('Set '+variable+' to replay paired valid and stale triples')
        with subprocess.Popen(shlex.split(cmd),text=True,stdin=subprocess.PIPE,stdout=subprocess.PIPE) as worker:
            for seed in (1513101,1513257):
                pairs = [(name,ref.encode(q)) for name,q,_ in dependent_public.requests(seed,True)
                         if name in ('collapsed','stale')]
                self.assertEqual(len(pairs),16)
                for i in range(0,len(pairs),2):
                    (first,valid),(second,stale) = pairs[i:i+2]
                    self.assertEqual((first,second),('collapsed','stale'))
                    self.assertEqual(valid['program'],stale['program'])
                    self.assertNotEqual(valid['blob'],stale['blob'])
                    good = request(worker,valid)
                    self.assertEqual(good['event']['verdict'],'fail')
                    self.assertEqual(good['blob'],valid['blob'])
                    self.assertIn('error',request(worker,stale))
            worker.stdin.close()
            self.assertEqual(worker.wait(),0)

    def test_ada_stale(self):
        self.check_stale('ADA_WORKER')

    def test_pascal_stale(self):
        self.check_stale('PASCAL_WORKER')

    def test_streams(self):
        data = report('dependent-health-same')
        self.assertEqual(set(data['workers']),UPDATED)
        self.assertEqual(set(data['sources']),set(report('dependent-switch-same')['sources'])
                         | {'dependent-health-streams.json'})
        inputs = set()
        for name,source in data['sources'].items():
            raw = (DIRECTORY/name).read_bytes()
            self.assertEqual(hashlib.sha256(raw).hexdigest(),source['sha256'])
            batch = json.loads(raw)
            if name.startswith('dependent-health'):
                self.assertEqual(batch['seed'],1514423)
                self.assertEqual(len(batch['batches']),6)
                for family in batch['batches']:
                    self.assertEqual((family['failures'],len(family['inputs'])),(0,32))
                    self.assertGreater(len({q['budget'] for q in family['inputs']}),1)
            qs = [dict(restore_seed(q),budget=q.get('budget',ref.OPTIONS['test_cases']))
                  for _,q in cases(batch,None)]
            self.assertEqual(len(qs),source['count'])
            inputs.update(map(key,qs))
            for groups in data['workers'].values():
                self.assertEqual(groups[name],dict(matched=len(qs),errors=0,differences=0))
        self.assertEqual(len(inputs),854)
