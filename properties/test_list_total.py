"""Keep large list replay, generation, historical controls and failures separate."""
import hashlib
import json
import os
import shlex
import subprocess
import unittest

import list_exhaustion
import list_copy_budget
import list_schedule
import list_precision_filter
import list_total
import list_total_budget
from affine_history import measure, ref, request
from test_masked_distance import PATHS
from test_wide_replay import DIRECTORY, report

STEPS = 'window multiple repair retune oversized cancel marked cut'.split()
BATCHES = [(1525101,''),(1525259,'-fresh'),(0,'-edge')]
REPLAY_ONLY = {'ada','pascal','fortran','cobol'}
CPP = {'cpp','cpp-adapted'}
LIVE = {path:cmd for path in PATHS
        if (cmd:=os.getenv('TOTAL_'+path.upper().replace('-','_')))}


def previous(path,step,seed):
    n = 6 if seed else 1
    if path in REPLAY_ONLY or (path=='c' and step in ('oversized','cancel')):
        return {'replay:error':n}
    if path=='lua':
        if step!='window':
            return {'replay:error':n}
        return {'replay:error':1,'replay:event':5} if seed==1525259 else {'replay:event':n}
    if path in CPP and step not in ('cancel','marked'):
        fits = 2 if seed==1525259 else 1
        result = {'replay:event' if step in ('retune','oversized') else 'exact':fits}
        if n>fits:
            result['replay:error'] = n-fits
        return result
    return {'exact':n}


class Total(unittest.TestCase):
    def check_inputs(self,data,seed,rows,digest,paths):
        self.assertEqual((data['seed'],data['examples'],data['sha256']),(seed,rows,digest))
        self.assertEqual(set(data['workers']),paths)
        self.assertEqual((data['hegeltest'],data['libhegel']),(ref.h.__version__,ref.h._native.version()))

    def test_replay(self):
        distinct = set()
        for seed,suffix in BATCHES:
            rows,cases,digest = list_total.campaign(seed)
            n = 6 if seed else 1
            self.assertEqual([len(r['prefix']) for r in rows],[2,3,4,5,8,11] if seed else [2])
            if seed:
                self.assertEqual(abs(sum(rows[2]['prefix'])),2**64)
            for row,h in zip(rows,cases,strict=True):
                prefix = row['prefix']
                self.assertGreaterEqual(abs(sum(prefix)),2**63)
                self.assertEqual([s for s,*_ in h],STEPS)
                self.assertEqual(len({q['blob'] for _,q,_ in h}),2)
                for s,q,r in h:
                    distinct.add(json.dumps(q,sort_keys=True))
                    event = r['trace'][0]
                    full = s in ('cancel','marked')
                    xs = prefix+[-v for v in reversed(prefix)] if full else prefix
                    self.assertEqual(event['draws'],[xs])
                    self.assertEqual(q['blob']==r['result']['blob'],full)
                    verdict = 'pass' if s=='repair' else 'reject' if s in ('retune','oversized') else 'fail'
                    self.assertEqual(event['verdict'],verdict)
                    self.assertEqual(q['program']['fail_at'],ref.encode(sum(xs)+(s=='repair')))
                    if s in ('marked','cut'):
                        flags = event['choice_nodes'][::2]
                        self.assertEqual([f['value'] for f in flags],[True]*len(xs)+[False])
                        self.assertEqual([f['was_forced'] for f in flags],
                                         [i<row['minimum'] for i in range(len(xs))]+[True])
            old,data = (report('list-total'+tag+suffix) for tag in ('-before',''))
            for batch in old,data:
                self.check_inputs(batch,seed,rows,digest,PATHS)
            for path,g in data['workers'].items():
                self.assertEqual(g,{s:dict(counts={'exact':n}) for s in STEPS})
                before = old['workers'][path]
                self.assertEqual(set(before),set(STEPS))
                for s in STEPS:
                    self.assertEqual(before[s]['counts'],previous(path,s,seed),(path,s,seed))
                if path in LIVE:
                    self.assertEqual(measure(LIVE[path],cases),g,path)
            comparison = list_total.public(seed)
            self.assertEqual(comparison,report('list-total-public'+suffix))
            self.assertEqual(comparison['subsets'],{s:dict(exact=n,total=n) for s in STEPS})
        self.assertEqual(len(distinct),96)

    def test_generation(self):
        distinct = set()
        for seed,suffix in [(1526101,''),(1526259,'-fresh')]:
            rows,cases,digest = list_total_budget.campaign(seed)
            data = report('list-total-budget'+suffix)
            self.check_inputs(data,seed,rows,digest,PATHS)
            for row,h in zip(rows,cases,strict=True):
                self.assertEqual(row['release'],abs(row['lo']*row['minimum']))
                self.assertGreaterEqual(row['release'],2**63)
                self.assertEqual([len(r['trace']) for _,q,r in h],[50,459,row['budget']])
                distinct.update(json.dumps(q,sort_keys=True) for _,q,_ in h)
            steps = ['health','exhaust','release']
            for path,g in data['workers'].items():
                self.assertEqual(set(g),set(steps))
                for group in g.values():
                    self.assertEqual(group['counts'],{'worker' if path in REPLAY_ONLY else 'exact':4})
                if path=='pascal':
                    update = report('pascal-list-total-budget'+suffix)
                    self.check_inputs(update,seed,rows,digest,{path})
                    g = update['workers'][path]
                    self.assertEqual(g,{s:dict(counts={'exact':4}) for s in steps})
                if path in LIVE:
                    self.assertEqual(measure(LIVE[path],cases),g,path)
            comparison = list_total_budget.public(seed)
            self.assertEqual(comparison,report('list-total-budget-public'+suffix))
            self.assertEqual(comparison['subsets'],{s:dict(exact=4,total=4) for s in steps})
        self.assertEqual(len(distinct),24)

    def test_controls(self):
        for path,scores in [('lua',[0,0,2,5,5,6,6,0]),('c',[6,6,6,6,0,6,6,6])]:
            control = report('list-total-control-'+path)
            self.assertEqual(control['sha256'],report('list-total')['sha256'])
            groups = control['workers'][path]
            for s,score in zip(STEPS,scores,strict=True):
                counts = {k:v for k,v in [('exact',score),('replay:event',6-score)] if v}
                self.assertEqual(groups[s]['counts'],counts)
                if score!=6:
                    self.assertEqual(groups[s]['first']['difference']['field'],'.verdict')
        replay = report('list-total-replay')
        self.assertTrue(replay['exact_blob'])
        self.assertEqual(replay['sources'],report('new-lists-strict')['sources'])
        for name,digest in replay['sources'].items():
            self.assertEqual(hashlib.sha256((DIRECTORY/name).read_bytes()).hexdigest(),digest)
        self.assertEqual(replay['workers'],{k:dict(replays=1126,changed=1126,above_window=101,
                                                  skipped=632) for k in PATHS})

    def test_cpp_regressions(self):
        for module,seeds in [(list_exhaustion,[1478001,1478149]),(list_precision_filter,[0,1478161])]:
            slug = module.__name__.replace('_','-')
            for seed,suffix in zip(seeds,['','-fresh']):
                rows,cases,digest = module.campaign(seed)
                old,current = (report('cpp-'+slug+tag+suffix) for tag in ('-before',''))
                for batch in old,current:
                    self.check_inputs(batch,seed,rows,digest,CPP)
                original = report(slug+suffix)
                self.assertEqual(original['sha256'],digest)
                for path in CPP:
                    groups = current['workers'][path]
                    self.assertEqual(groups,original['workers']['c'])
                    self.assertEqual(set(groups),set(old['workers'][path]))
                    for s in groups:
                        fault = 'exact' if s in ('release','accept') else 'generate:.verdict'
                        counts = {'worker' if path=='cpp' else fault:6}
                        self.assertEqual(old['workers'][path][s]['counts'],counts)
                    if path in LIVE:
                        self.assertEqual(measure(LIVE[path],cases),groups,path)

    @unittest.skipUnless(LIVE,'set TOTAL_<WORKER> for rejection controls')
    def test_observation(self):
        h = list_total.campaign(0)[1][0]
        for path,cmd in LIVE.items():
            with subprocess.Popen(shlex.split(cmd),text=True,stdin=subprocess.PIPE,stdout=subprocess.PIPE) as w:
                for step,q,_ in h:
                    if step not in ('retune','oversized'):
                        continue
                    self.assertEqual(request(w,q)['event']['verdict'],'reject')
                    ordinary = q.copy()
                    del ordinary['observe_rejection']
                    for invalid in (ordinary,dict(q,observe_rejection=False),
                                    dict(q,blob=list_total.canonical((1,)))):
                        reply = request(w,invalid)
                        self.assertIn('error',reply,(path,step))
                        self.assertNotIn('event',reply)
                w.stdin.close()
                self.assertEqual(w.wait(),0)

    def test_order(self):
        import list_order
        steps = 'grouped paired wide zero repair stop force recover'.split()
        for seed,suffix in [(1527101,''),(1527259,'-fresh'),(0,'-edge')]:
            rows,cases,digest = list_order.campaign(seed)
            batch = report('list-order'+suffix)
            self.check_inputs(batch,seed,rows,digest,PATHS)
            n = len(rows)
            for row,h in zip(rows,cases,strict=True):
                self.assertEqual([s for s,q,r in h],steps)
                self.assertNotEqual(h[0][1]['blob'],h[1][1]['blob'])
                self.assertEqual([r['trace'][0]['verdict'] for _,_,r in h[:-1]],
                                 'fail fail reject fail pass reject fail'.split())
                self.assertEqual(h[5][1]['blob'],h[6][1]['blob'])
                i = len(row['prefix'])*2
                for j,forced in [(5,False),(6,True)]:
                    marker = h[j][2]['trace'][0]['choice_nodes'][i]
                    self.assertEqual((marker['value'],marker['was_forced']),(forced,forced))
                self.assertTrue(h[-1][2]['retry'])
            for path,groups in batch['workers'].items():
                self.assertEqual(groups,{s:dict(counts={'exact':n}) for s in steps})
                if path in LIVE:
                    self.assertEqual(measure(LIVE[path],cases),groups,path)
            comparison = list_order.public(seed)
            self.assertEqual(comparison,report('list-order-public'+suffix))
            self.assertEqual(comparison['subsets'],{s:dict(exact=n,total=n) for s in steps[:-1]})
        control = report('list-order-control-c')
        self.assertEqual(control['sha256'],report('list-order')['sha256'])
        for s in steps:
            counts = {'replay:event':6}
            if s in ('wide','stop'):
                counts = {'exact':1,'replay:event':5}
            if s=='recover':
                counts = {'control:replay:event':6}
            self.assertEqual(control['workers']['c'][s]['counts'],counts)

    def test_stale_retry_detection(self):
        from unittest.mock import patch
        import list_order
        from affine_history import check_step
        _,short,expected = list_order.campaign(0)[1][0][-1]
        _,result = expected['control']
        valid = dict(event=result['trace'][0],blob=result['result']['blob'])
        poisoned = dict(valid,event=dict(valid['event'],verdict='reject'))
        with patch('affine_history.request',side_effect=[valid,dict(error='short'),poisoned]):
            diff = check_step(None,short,expected)
        self.assertEqual(diff['category'],'retry:replay:event')

    def test_copy_budget(self):
        steps = [shape+'-'+part for shape in ('pair','four')
                 for part in ('single','ten','next','extend','shadow')]
        for seed,suffix in [(0,'-edge'),(1528101,''),(1528259,'-fresh')]:
            rows,cases,digest = list_copy_budget.campaign(seed)
            self.assertTrue(all(list_copy_budget.reached(row) for row in rows))
            n = 2 if seed else 1
            for tag,unsupported in [('-before',REPLAY_ONLY),('',REPLAY_ONLY-{'pascal'})]:
                batch = report('list-copy-budget'+tag+suffix)
                self.check_inputs(batch,seed,rows,digest,PATHS)
                for path,groups in batch['workers'].items():
                    self.assertEqual(set(groups),set(steps))
                    for group in groups.values():
                        self.assertEqual(group['counts'],{'worker' if path in unsupported else 'exact':n})
                    if not tag and path in LIVE:
                        self.assertEqual(measure(LIVE[path],cases),groups,path)
            comparison = list_copy_budget.public(seed)
            self.assertEqual(comparison,report('list-copy-budget-public'+suffix))
            self.assertEqual(comparison['subsets'],{s:dict(exact=n,total=n) for s in steps})
        for mode in ('disabled','uncached'):
            control = report('list-copy-budget-control-'+mode)
            self.assertEqual(control['sha256'],report('list-copy-budget-edge')['sha256'])
            for s in steps:
                verdict = 'generate:.choice_nodes' if s.endswith(('-next','-extend')) else 'exact'
                self.assertEqual(control['workers']['pascal'][s]['counts'],{verdict:1})

    def test_pascal_generation(self):
        for module,seeds in [(list_schedule,[1477001,1477119]),(list_exhaustion,[1478001,1478149]),
                             (list_precision_filter,[0,1478161])]:
            slug = module.__name__.replace('_','-')
            for seed,suffix in zip(seeds,['','-fresh']):
                rows,cases,digest = module.campaign(seed)
                prior = report(slug+suffix)
                self.assertEqual(prior['sha256'],digest)
                for tag in ('-before',''):
                    batch = report('pascal-'+slug+tag+suffix)
                    self.check_inputs(batch,seed,rows,digest,{'pascal'})
                    groups = batch['workers']['pascal']
                    self.assertEqual(groups.keys(),prior['workers']['python'].keys())
                    for step,g in groups.items():
                        fail = tag and step not in ('full','cut','reopen','repair','omit')
                        self.assertEqual(g['counts'],{'worker' if fail else 'exact':len(rows)})
                    if not tag and 'pascal' in LIVE:
                        self.assertEqual(measure(LIVE['pascal'],cases),groups)
        archive = report('pascal-list-archive')
        prior = report('list-total-replay')
        self.assertTrue(archive['exact_blob'])
        self.assertEqual(archive['sources'],prior['sources'])
        self.assertEqual(archive['workers'],{'pascal':prior['workers']['pascal']})
        batch = report('pascal-list-random')
        self.assertEqual(batch['seed'],1528337)
        self.assertEqual([(b['family'],len(b['inputs']),b['failures']) for b in batch['batches']],
                         [(name,128,0) for name in ('list','list-precision','list-saturation',
                                                   'list-boundaries','fixed-vector-copies')])

    def test_late_health(self):
        import list_late_health as law
        steps = 'gate copies suppress early resume tighten'.split()
        distinct = set()
        for seed,suffix in [(1529101,''),(1529259,'-fresh')]:
            rows,cases,digest = law.campaign(seed)
            distinct.update(json.dumps(q,sort_keys=True) for h in cases for _,q,r in h)
            batch = report('list-late-health'+suffix)
            self.check_inputs(batch,seed,rows,digest,PATHS)
            for path,groups in batch['workers'].items():
                status = 'worker' if path in ('ada','fortran','cobol') else 'exact'
                self.assertEqual(groups.keys(),set(steps))
                for group in groups.values():
                    self.assertEqual(group['counts'],{status:5})
                if path in LIVE:
                    self.assertEqual(measure(LIVE[path],cases),groups,path)
            public = law.public(seed)
            self.assertEqual(public,report('list-late-health-public'+suffix))
            self.assertEqual(public['subsets'],{s:dict(exact=5,total=5) for s in steps})
        self.assertEqual(len(distinct),50)
        for mode,failed,category in [('early',['early'],'length:rust:filter_too_much'),
                                      ('late',['copies'],'length:candidate:filter_too_much'),
                                      ('abort',['copies','suppress','resume'],'generate:.choice_nodes')]:
            mutant = report('list-late-health-control-'+mode)
            self.assertEqual(mutant['sha256'],report('list-late-health')['sha256'])
            for s in steps:
                self.assertEqual(mutant['workers']['c'][s]['counts'],{category if s in failed else 'exact':5})
