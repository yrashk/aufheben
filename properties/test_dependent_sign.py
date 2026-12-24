"""Keep the signed boundary histories separate from decimal powers."""
import hashlib
import os
import shlex
import subprocess
import unittest

import dependent_decimal
import dependent_failure
import dependent_gate
import dependent_history
import dependent_round
import dependent_switch
import dependent_width
from affine_history import measure, request, ref
from dependent_sign import campaign
from test_dependent_decimal import BATCHES as DECIMAL, STEPS
from test_dependent_switch import key
from test_masked_distance import PATHS
from test_wide_replay import DIRECTORY, report
from wide_replay import envelope, tape

BATCHES = [(0,'-edge'),(1521101,''),(1521259,'-fresh')]
WORKER = os.getenv('SIGN_C')


class SignedIntervals(unittest.TestCase):
    def test_profiles(self):
        inputs,controls = set(),set()
        for seed,suffix in BATCHES:
            rows,histories,digest = campaign(seed)
            n = 8 if seed else 1
            centers = {r['center'] for r in rows}
            widths = (128,192,1088,2048)
            self.assertEqual(centers, {x for w in widths for x in (-(1<<(w-1)),(1<<(w-1))-1)}
                             if seed else {2**1087-1})
            for row,h in zip(rows,histories,strict=True):
                self.assertEqual([s for s,*_ in h],STEPS)
                self.assertGreater(min(row['left'],row['right']),0)
                self.assertEqual(bool(row['tail']),bool(seed))
                inputs.update(key(q) for _,q,_ in h)
                controls.update(key(r['control'][0]) for _,_,r in h[3:])
            before = report('dependent-sign-before'+suffix)
            after = report('dependent-sign'+suffix)
            for batch in before,after:
                self.assertEqual((batch['seed'],batch['sha256'],batch['examples']),(seed,digest,rows))
                self.assertEqual(set(batch['workers']),PATHS)
                self.assertEqual((batch['hegeltest'],batch['libhegel']),
                                 (ref.h.__version__,ref.h._native.version()))
            exact = {s:dict(counts={'exact':n}) for s in STEPS}
            for path,g in after['workers'].items():
                self.assertEqual(g,exact)
                old = before['workers'][path]
                if path!='c':
                    self.assertEqual(old,g)
                    continue
                self.assertEqual(set(old),set(STEPS))
                for s in STEPS:
                    category = 'control:replay:error' if s in STEPS[3:] else 'replay:error'
                    self.assertEqual(old[s]['counts'],{category:4,'exact':4} if seed else {category:1})
            public = dependent_decimal.public(seed,binary=True)
            self.assertEqual(public,report('dependent-sign-public'+suffix))
            self.assertEqual(public['subsets'],{s:dict(exact=n,total=n) for s in STEPS})
            if WORKER:
                self.assertEqual(measure(WORKER,histories),exact)
        self.assertEqual((len(inputs),len(controls),len(controls-inputs)),(102,51,34))

    def test_controls(self):
        mutations = report('dependent-sign-control')
        self.assertEqual(mutations['sha256'],report('dependent-sign')['sha256'])
        for fault,scores in [('carry',[4]*6),('extend',[0,0,8,4,4,8])]:
            groups = mutations['workers'][fault]
            self.assertEqual([groups[s]['counts'].get('exact',0) for s in STEPS],scores)
            self.assertTrue(all(sum(g['counts'].values())==8 for g in groups.values()))
        replay = report('dependent-sign-replay')
        self.assertTrue(replay['exact_blob'])
        name = 'dependent-failure-history.json'
        self.assertEqual(replay['sources'],{name:hashlib.sha256((DIRECTORY/name).read_bytes()).hexdigest()})
        self.assertEqual(replay['workers'],{'c':dict(changed=9,replays=9,skipped=0)})

    def test_decimal_recheck(self):
        for seed,suffix in DECIMAL:
            prior = report('dependent-decimal'+suffix)
            current = report('c-dependent-decimal'+suffix)
            for k in ('seed','sha256','examples','hegeltest','libhegel'):
                self.assertEqual(prior[k],current[k])
            groups = {s:dict(counts={'exact':8 if seed else 1}) for s in STEPS}
            self.assertEqual(current['workers'],{'c':groups})
            if WORKER:
                self.assertEqual(measure(WORKER,dependent_decimal.campaign(seed)[1]),groups)

    @unittest.skipUnless(WORKER,'set SIGN_C to replay earlier C histories')
    def test_retained(self):
        for mod in (dependent_history,dependent_failure,dependent_gate,dependent_round,
                    dependent_width,dependent_switch):
            for _,suffix in BATCHES:
                if mod==dependent_history and suffix=='-edge':
                    continue
                name = mod.__name__.replace('_','-')+suffix
                data = report(name)
                _,histories,digest = mod.campaign(data['seed'])
                self.assertEqual(digest,data['sha256'])
                self.assertEqual(measure(WORKER,histories),data['workers']['c'],name)

    @unittest.skipUnless(WORKER,'set SIGN_C for malformed tape checks')
    def test_suffix_and_outer_bounds(self):
        x = -(1<<1087)
        p = dict(kind='dependent',lo=x-1,hi=x+1,fail_at=x)
        triple = b''.join(tape(v,3)[4:] for v in (x+1,x-1,x))
        with subprocess.Popen(shlex.split(WORKER),text=True,stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE) as worker:
            def replay(raw,program=p):
                return request(worker,ref.encode(dict(op='replay',program=program,blob=envelope(raw))))
            raw = bytes([3,0,0,0])+triple
            self.assertEqual(replay(raw)['event']['verdict'],'fail')
            for bad in (raw[:-1],bytes([4])+raw[1:]+b'\x05',bytes([2])+raw[1:],
                        raw[:4]+b'\x01\x01'+triple):
                self.assertIn('error',replay(bad))
            for limit in (dict(lo=x),dict(hi=x)):
                self.assertIn('error',replay(raw,dict(p,**limit)))
            worker.stdin.close()
            self.assertEqual(worker.wait(),0)
