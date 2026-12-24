"""Keep supported parity paths separate from wide divisor paths."""
import hashlib
import os
import shlex
import subprocess
import unittest

import dependent_gate
import divisor_edge
import projected_release
from affine_history import measure, ref, request
from dependent_modulus import campaign, public
from test_dependent_gate import BATCHES as SMALL, STEPS as ORIGINAL
from test_dependent_switch import key
from test_masked_distance import PATHS
from test_wide_replay import DIRECTORY, report

BATCHES = [(1523101,''),(1523259,'-fresh'),(0,'-edge')]
STEPS = ORIGINAL + ['retune']
CHANGED = {'c','cobol','lua'}
LIVE = {path:os.environ['MODULUS_'+path.upper()] for path in CHANGED
        if 'MODULUS_'+path.upper() in os.environ}


class Modulus(unittest.TestCase):
    def test_dependent(self):
        distinct = set()
        for seed,suffix in BATCHES:
            rows,cases,digest = campaign(seed)
            n = 8 if seed else 1
            self.assertEqual([r['divisor'].bit_length() for r in rows],
                             [64,65,128,192,1087,1088,1536,2048] if seed else [1088])
            if not seed:
                self.assertEqual(rows,[dict(odd=-(2**1087+1),divisor=2**1087+1,
                                            reverse=True,padding=0,tail=[])])
            for row,h in zip(rows,cases,strict=True):
                self.assertEqual([s for s,*_ in h],STEPS)
                self.assertEqual(len({q['blob'] for _,q,_ in h}),3)
                self.assertEqual(h[0][1]['blob'],h[-1][1]['blob'])
                self.assertEqual(dict(h[0][1]['program'],multiple_of=ref.encode(row['divisor']+2)),
                                 h[-1][1]['program'])
                for s,q,r in h:
                    distinct.add(key(q))
                    e = r['trace'][0]
                    x = row['odd']
                    if s in ('joint','repair'):
                        x += row['divisor']
                    elif s in ('even','divisor'):
                        x += 1
                    self.assertEqual(e['draws'][-1],ref.encode(x))
                    d = 1 if s=='even' else row['divisor']+2*(s=='retune')
                    self.assertEqual(q['program']['multiple_of'],ref.encode(d))
                    reject = x%d or (q['program']['even_only'] and x%2)
                    hit = ref.encode(x)==q['program']['fail_at']==q['program']['fail_through']
                    self.assertEqual(e['verdict'],'reject' if reject else 'fail' if hit else 'pass')
                    self.assertEqual(q['blob']==r['result']['blob'],not seed)
            comparison = public(seed)
            self.assertEqual(comparison,report('dependent-modulus-public'+suffix))
            self.assertEqual(comparison['subsets'],{s:dict(exact=n,total=n) for s in STEPS})
            for tag in ('-before',''):
                data = report('dependent-modulus'+tag+suffix)
                self.assertEqual((data['seed'],data['sha256'],data['examples']),(seed,digest,rows))
                self.assertEqual((data['hegeltest'],data['libhegel']),(ref.h.__version__,ref.h._native.version()))
                self.assertEqual(set(data['workers']),PATHS)
                for path,groups in data['workers'].items():
                    self.assertEqual(set(groups),set(STEPS))
                    for s,g in groups.items():
                        misses = 0
                        if tag and path in CHANGED and s!='even':
                            misses = {'c':3 if seed else 1,'lua':0 if s in ('parity','outside') else n,
                                      'cobol':n}[path]
                        counts = {'exact':n-misses} if misses<n else {}
                        if misses:
                            counts['replay:error'] = misses
                        self.assertEqual(g['counts'],counts,(seed,path,s))
                        self.assertEqual('first' in g,bool(misses))
            for path,cmd in LIVE.items():
                self.assertEqual(measure(cmd,cases),data['workers'][path])
        self.assertEqual(len(distinct),136)

    def test_faults(self):
        for path,steps,misses in [('c',{'divisor','retune'},3),('lua',{'joint','repair'},1),
                                  ('cobol',{'odd','joint','repair'},8)]:
            data = report('dependent-modulus-control-'+path)
            source = report('dependent-modulus'+('-edge' if path=='lua' else ''))
            self.assertEqual(data['sha256'],source['sha256'])
            n = len(source['examples'])
            groups = data['workers'][path]
            self.assertEqual(set(groups),set(STEPS))
            for s,g in groups.items():
                counts = {'exact':n}
                if s in steps:
                    counts = {'replay:event':misses}
                    if n>misses:
                        counts['exact'] = n-misses
                    self.assertEqual(g['first']['difference']['field'],'.verdict')
                self.assertEqual(g['counts'],counts)
        replay = report('dependent-modulus-replay')
        self.assertTrue(replay['exact_blob'])
        name = 'dependent-failure-history.json'
        self.assertEqual(replay['sources'],{name:hashlib.sha256((DIRECTORY/name).read_bytes()).hexdigest()})
        self.assertEqual(replay['workers'],{k:dict(changed=9,replays=9,skipped=0) for k in CHANGED})

    def test_live_controls(self):
        if not LIVE:
            self.skipTest('set MODULUS_C, MODULUS_LUA or MODULUS_COBOL')
        for path,cmd in LIVE.items():
            for seed,_ in SMALL:
                _,cases,_ = dependent_gate.campaign(seed)
                self.assertEqual(measure(cmd,cases),{s:dict(counts={'exact':len(cases)}) for s in ORIGINAL})
            _,h,_ = campaign(0)
            with subprocess.Popen(shlex.split(cmd),text=True,stdin=subprocess.PIPE,stdout=subprocess.PIPE) as w:
                for s,q,_ in h[0]:
                    if s not in ('divisor','retune'):
                        continue
                    self.assertEqual(request(w,q)['event']['verdict'],'reject')
                    ordinary = q.copy()
                    del ordinary['observe_rejection']
                    for invalid in (ordinary,dict(q,observe_rejection=False),
                                    dict(q,program=dict(q['program'],multiple_of=0)),
                                    dict(q,program=dict(q['program'],multiple_of=ref.encode(-2**1087)))):
                        reply = request(w,invalid)
                        self.assertIn('error',reply,(path,s))
                        self.assertNotIn('event',reply)
                w.stdin.close()
                self.assertEqual(w.wait(),0)

    def test_projected_histories(self):
        extra = {'lua','cobol','racket','kotlin'}
        for seed,suffix in [(0,''),(1504301,''),(1504417,'-fresh')]:
            if seed:
                name = 'projected-release'+suffix
                prior = report('modulus-projected-release-before'+suffix)
                rows,cases,digest = projected_release.campaign(seed)
            else:
                name = 'divisor-edge'
                prior = report('modulus-divisor-edge')
                rows,cases,digest = divisor_edge.campaign(seed)
            base,update = report(name),report('cobol-'+name)
            for batch in base,prior,update:
                self.assertEqual((batch['seed'],batch['examples'],batch['sha256']),(seed,rows,digest))
                for k in ('hegeltest','libhegel'):
                    self.assertEqual(batch[k],base[k])
            self.assertEqual(set(prior['workers']),extra if seed else PATHS)
            self.assertEqual(set(update['workers']),{'cobol'})
            steps = {s for s,*_ in cases[0]}
            exact = {s:dict(counts={'exact':len(cases)}) for s in steps}
            self.assertEqual(update['workers']['cobol'],exact)
            for path,groups in prior['workers'].items():
                if path!='cobol':
                    self.assertEqual(groups,exact)
                    continue
                self.assertEqual(set(groups),steps)
                for s,g in groups.items():
                    replay = not seed and s.endswith(('_replay','_repair'))
                    self.assertEqual(g['counts'],{'exact' if replay else 'worker':len(cases)})
            for path,cmd in LIVE.items():
                self.assertEqual(measure(cmd,cases),exact,(path,name))

    def test_replay_after_generation_change(self):
        for _,suffix in BATCHES:
            name = 'dependent-modulus'+suffix
            prior,update = report(name),report('cobol-'+name)
            self.assertEqual(update,dict(prior,revision=update['revision'],
                                           workers={'cobol':prior['workers']['cobol']}))
