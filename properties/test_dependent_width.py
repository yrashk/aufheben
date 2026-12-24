"""Independent mixed-width tape checks and retained Lua controls."""
import hashlib
import os
import shlex
import subprocess
import unittest

import dependent_failure
import dependent_gate
import dependent_history
import dependent_public
import dependent_switch
from affine_history import measure, request
from dependent_width import campaign, fixed
from mixed_campaign import payload
from lua_diagnostics import stable_diagnostics
from test_dependent_switch import key
from test_masked_distance import PATHS
from test_wide_replay import DIRECTORY, report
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
            after = report('dependent-width'+suffix)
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

    def test_mutations(self):
        data = report('dependent-width-control')
        self.assertEqual(data['sha256'],report('dependent-width')['sha256'])
        for path in ('signed','extension'):
            groups = data['workers'][path]
            for s in STEPS:
                if path=='extension':
                    category = 'replay:tape'
                elif s in ('canonical','extended'):
                    category = 'exact'
                elif s in ('legacy','reverse'):
                    category = 'replay:error'
                else:
                    category = 'replay:event'
                self.assertEqual(groups[s]['counts'],{category:6})

    def test_diagnostic_identity(self):
        old = dict(category='worker', error='lua/hegel.lua:74: expected ordered integer bounds')
        current = dict(old, error='lua/hegel.lua:75: expected ordered integer bounds')
        self.assertEqual(stable_diagnostics(old), stable_diagnostics(current))
        for change in ('other.lua:74: expected ordered integer bounds', 'hegel.lua:75: invalid replay'):
            self.assertNotEqual(stable_diagnostics(old), stable_diagnostics(dict(old, error='lua/'+change)))
        self.assertNotEqual(stable_diagnostics(old), stable_diagnostics(dict(old, category='replay:error')))
        self.assertEqual(stable_diagnostics({'draws':[old['error']]}), {'draws':[old['error']]})

    def test_retained(self):
        for module,seeds in [(dependent_gate,[1516101,1516257,0]),
                             (dependent_failure,[1515101,1515257,0]),
                             (dependent_switch,[1513101,1513257,0]),
                             (dependent_history,[1479001,1479137])]:
            for seed,suffix in zip(seeds,['','-fresh','-edge']):
                name = module.__name__.replace('_','-')+suffix
                previous,update = report(name),report('lua-'+name)
                for k in ('seed','examples','sha256','hegeltest','libhegel'):
                    self.assertEqual(previous[k],update[k])
                groups = update['workers']['lua']
                self.assertEqual(set(groups),set(previous['workers']['lua']))
                for s,g in groups.items():
                    if s in ('before_copy','copy','filtered','search'):
                        expected = previous['workers']['lua'][s]['counts']
                    else:
                        expected = {'exact':len(update['examples'])}
                    self.assertEqual(g['counts'],expected,(name,s))
                if cmd := os.getenv('LUA_WORKER'):
                    _,histories,digest = module.campaign(seed)
                    self.assertEqual(digest,update['sha256'])
                    self.assertEqual(stable_diagnostics(measure(cmd,histories)),
                                     stable_diagnostics(groups))
        replay = report('dependent-width-replay')
        self.assertTrue(replay['exact_blob'])
        name = 'dependent-failure-history.json'
        self.assertEqual(replay['sources'],{name:hashlib.sha256((DIRECTORY/name).read_bytes()).hexdigest()})
        self.assertEqual(replay['workers'],{'lua':dict(changed=9,replays=9,skipped=0)})

    def test_scalar_tapes(self):
        for mode,source in [('basic','wide-replay-before'),('suffix','wide-tail-before'),
                            ('streams','wide-streams-before')]:
            data = report('lua-wide-replay-'+mode)
            self.assertEqual(data['sources'],report('wide-replay-before')['sources'])
            lua = data['workers']['lua']
            self.assertEqual(lua['matched'],80)
            self.assertEqual(set(lua['groups']),set(next(iter(report(source)['workers'].values()))['groups']))
            for group in lua['groups'].values():
                self.assertEqual(group,dict(matched=80,untested=0,differences=0))
