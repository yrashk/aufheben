"""Check filters before an assertion, including after the assertion changes."""
import hashlib
import os
import shlex
import subprocess
import unittest

from affine_history import measure, request
from dependent_gate import campaign, canonical, public, ref
from test_dependent_switch import key
from test_masked_distance import PATHS
from test_wide_replay import DIRECTORY, report

BATCHES = [(0,'-edge'),(1516101,''),(1516257,'-fresh')]
WORKERS = {'ada':'ADA_WORKER', 'pascal':'PASCAL_WORKER', 'fortran':'FORTRAN_WORKER',
           'cpp':'GIANT_CPP', 'cpp-adapted':'GIANT_CPP_ADAPTED'}
REJECTED = {'parity','divisor','outside'}
STEPS = 'odd parity even divisor joint repair outside'.split()


class Gate(unittest.TestCase):
    def test_programs(self):
        distinct = set()
        for seed,suffix in BATCHES:
            rows,histories,digest = campaign(seed)
            n = 6 if seed else 1
            self.assertEqual(len(rows),n)
            for row,h in zip(rows,histories,strict=True):
                self.assertEqual([step for step,*_ in h],STEPS)
                self.assertEqual([r['trace'][0]['verdict'] for _,_,r in h],
                                 ['fail','reject','fail','reject','fail','pass','reject'])
                odd = row['odd']
                for s,q,r in h:
                    distinct.add(key(q))
                    xs = r['trace'][0]['draws']
                    x = odd if s in ('odd','parity','outside') else odd+1 if s in ('even','divisor') else odd+row['divisor']
                    self.assertEqual(xs[2],ref.encode(x))
                    self.assertEqual(q['blob']==r['result']['blob'],not seed)
                self.assertEqual(len({q['blob'] for _,q,_ in h}),3)
            comparison = public(seed)
            self.assertEqual(comparison,report('dependent-gate-public'+suffix))
            self.assertEqual(comparison['subsets'],{s:dict(exact=n,total=n) for s in STEPS})
            before = report('dependent-gate-before'+suffix)
            self.assertEqual((before['examples'],before['seed'],before['sha256']),(rows,seed,digest))
            self.assertEqual(set(before['workers']),PATHS)
            after = report('dependent-gate'+suffix)
            for k in ('seed','examples','sha256','hegeltest','libhegel'):
                self.assertEqual(after[k],before[k])
            self.assertEqual(set(after['workers']),PATHS)
            for path in PATHS:
                for data in (before,after):
                    groups = data['workers'][path]
                    self.assertEqual(set(groups),set(STEPS))
                    for step,group in groups.items():
                        lost = path in WORKERS and data is before and step in REJECTED
                        if lost or path=='cobol':
                            counts = {'replay:error':n}
                        elif path=='lua' and seed:
                            counts = {'exact':1,'replay:error':5}
                        else:
                            counts = {'exact':n}
                        self.assertEqual(group['counts'],counts,(path,step,seed))
                        self.assertEqual('first' in group,'replay:error' in counts)
            for path,variable in WORKERS.items():
                cmd = os.getenv(variable)
                if cmd:
                    self.assertEqual(measure(cmd,histories),{s:dict(counts={'exact':n}) for s in STEPS},path)
        self.assertEqual(len(distinct),84)

    def test_controls_and_rechecks(self):
        controls = report('dependent-gate-control')
        self.assertEqual(controls['sha256'],report('dependent-gate')['sha256'])
        for mutant,changed in [('parity',{'parity','outside'}),('divisor',{'divisor'})]:
            groups = controls['workers'][mutant]
            for step in STEPS:
                self.assertEqual(groups[step]['counts'],{'replay:event' if step in changed else 'exact':6})
                if step in changed:
                    self.assertEqual(groups[step]['first']['difference'],
                        dict(category='replay:event',field='.verdict',rust='reject',
                             candidate='pass' if step=='outside' else 'fail'))
        replay = report('dependent-gate-replay')
        self.assertTrue(replay['exact_blob'])
        name = 'dependent-failure-history.json'
        self.assertEqual(replay['sources'],{name:hashlib.sha256((DIRECTORY/name).read_bytes()).hexdigest()})
        self.assertEqual(replay['workers'],{k:dict(changed=9,replays=9,skipped=0) for k in WORKERS})

    def test_observation_requires_completed_triple_and_opt_in(self):
        if not any(os.getenv(v) for v in WORKERS.values()):
            self.skipTest("Set a native worker to exercise opt-in and stale recordings")
        h = campaign(0)[1][0]
        for path,variable in WORKERS.items():
            cmd = os.getenv(variable)
            if not cmd:
                continue
            with subprocess.Popen(shlex.split(cmd),text=True,stdin=subprocess.PIPE,stdout=subprocess.PIPE) as worker:
                for step,q,_ in h:
                    if step not in REJECTED:
                        continue
                    self.assertEqual(request(worker,q)['event']['verdict'],'reject')
                    ordinary = q.copy()
                    del ordinary['observe_rejection']
                    for invalid in (ordinary,dict(q,observe_rejection=False),
                                    dict(q,observe_rejection="true"),dict(q,observe_rejection=1),
                                    dict(q,blob=canonical((0,-3))),
                                    dict(q,blob=canonical((0,0,-3))),
                                    dict(q,program=dict(q['program'],multiple_of=0))):
                        answer = request(worker,invalid)
                        self.assertIn('error',answer,(path,invalid))
                        self.assertNotIn('event',answer)
                worker.stdin.close()
                self.assertEqual(worker.wait(),0)
