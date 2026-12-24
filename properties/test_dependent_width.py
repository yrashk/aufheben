"""Independent mixed-width tape checks and retained Lua controls."""
import os
import shlex
import subprocess
import unittest

import dependent_public
from affine_history import measure, request
from dependent_width import campaign, fixed
from mixed_campaign import payload
from test_dependent_switch import key
from test_masked_distance import PATHS
from test_wide_replay import report
from wide_replay import envelope

BATCHES = [(0,'-edge'),(1517101,''),(1517257,'-fresh')]
STEPS = 'canonical legacy extended reverse high repair low'.split()


class Width(unittest.TestCase):
    def test_histories(self):
        inputs,formats = set(),set()
        for seed,suffix in BATCHES:
            rows,histories,digest = campaign(seed)
            n = 6 if seed else 1
            self.assertEqual(len(rows),n)
            for row,h in zip(rows,histories,strict=True):
                self.assertEqual([s for s,*_ in h],STEPS)
                inputs.update(key(q) for _,q,_ in h)
                _,legacy,result = h[1]
                raw = payload(legacy['blob'])
                width = row['width']
                self.assertEqual(int.from_bytes(raw[:4],'little'),3+len(row['tail']))
                self.assertEqual(raw[4:6],bytes([0,3 if width==8 else 4]))
                self.assertEqual(raw[6+width:8+width],bytes([0,8 if width==8 else 9]))
                self.assertGreaterEqual(raw[7+2*width],128)
                formats.add((width,row.get('small',1)))
                self.assertEqual([r for _,_,r in h[:3]],[result]*3)
                self.assertEqual(h[4][1]['blob'],h[5][1]['blob'])
                self.assertEqual(h[4][2]['trace'][0]['verdict'],'fail')
                self.assertEqual(h[5][2]['trace'][0]['verdict'],'pass')
                self.assertEqual(h[4][2]['result'],h[5][2]['result'])
            public = dependent_public.run(seed,width=True)
            self.assertEqual(public,report('dependent-width-public'+suffix))
            self.assertEqual(public['subsets'],{s:dict(exact=n,total=n) for s in STEPS})
            before = report('dependent-width-before'+suffix)
            self.assertEqual((before['examples'],before['seed'],before['sha256']),(rows,seed,digest))
            self.assertEqual(set(before['workers']),PATHS)
            for path,groups in before['workers'].items():
                status = 'replay:error' if path in ('lua','cobol') else 'exact'
                self.assertEqual({s:g['counts'] for s,g in groups.items()},{s:{status:n} for s in STEPS})
            if cmd := os.getenv('LUA_WORKER'):
                self.assertEqual(measure(cmd,histories),{s:dict(counts={'exact':n}) for s in STEPS})
        self.assertEqual(formats,{(w,s) for w in (8,16) for s in (1,2,4)})
        self.assertEqual(len(inputs),83)

    def test_alternate_inner_and_invalid(self):
        cmd = os.getenv('LUA_WORKER')
        if not cmd:
            self.skipTest('Set LUA_WORKER to replay malformed and unsigned recordings')
        h = campaign(0)[1][0]
        q = h[1][1]
        prefix = payload(q['blob'])[:-3]
        with subprocess.Popen(shlex.split(cmd),text=True,stdin=subprocess.PIPE,stdout=subprocess.PIPE) as worker:
            for width in (1,2,4):
                high = (1 << (8*width))-1
                raw = prefix+fixed(high,width,True)
                edited = dict(q,program=dict(q['program'],fail_at=high,fail_through=high))
                good = request(worker,dict(edited,blob=envelope(raw)))
                self.assertEqual(good['event']['draws'][2],high)
                self.assertEqual(good['event']['verdict'],'fail')
                for damaged in (raw[:-1],prefix+b'\x00\x0b',prefix+fixed(2**63+1,8,True)):
                    self.assertIn('error',request(worker,dict(edited,blob=envelope(damaged))))
            worker.stdin.close()
            self.assertEqual(worker.wait(),0)
