"""Require exact success on the control before crediting a stale replay."""
import hashlib
import os

import dependent_failure
import dependent_gate
import dependent_history
import dependent_round
import dependent_switch
import dependent_width
import unittest
from unittest.mock import patch

from affine_history import check_step, measure
from dependent_decimal import campaign, public
from test_dependent_switch import key
from test_masked_distance import PATHS
from test_wide_replay import DIRECTORY, report

BATCHES = [(0,'-edge'), (1519101,''), (1519259,'-fresh')]
STEPS = ['interior','repair','collapse','below','above','singleton']


class Decimal(unittest.TestCase):
    def test_decimal(self):
        inputs,controls = set(),set()
        for seed,suffix in BATCHES:
            rows,histories,digest = campaign(seed)
            n = 8 if seed else 1
            self.assertEqual(len(rows),n)
            for row,h in zip(rows,histories,strict=True):
                self.assertEqual([s for s,*_ in h],STEPS)
                self.assertEqual(h[0][1]['blob'],h[1][1]['blob'])
                self.assertEqual(h[0][2]['result'],h[1][2]['result'])
                self.assertEqual(h[0][1]['blob']==h[0][2]['result']['blob'],not seed)
                inputs.update(key(q) for _,q,_ in h)
                for step,q,r in h[3:]:
                    control,result = r['control']
                    controls.add(key(control))
                    self.assertNotEqual(q['blob'],control['blob'])
                    self.assertEqual(q['program'],control['program'])
                    event = result['trace'][0]
                    self.assertEqual(event['verdict'],'fail')
                    self.assertEqual(event['draws'][:2],r['prefix'])
            comparison = public(seed)
            self.assertEqual(comparison,report('dependent-decimal-public'+suffix))
            self.assertEqual(comparison['subsets'],{s:dict(exact=n,total=n) for s in STEPS})
            before = report('dependent-decimal-before'+suffix)
            self.assertEqual((before['seed'],before['examples'],before['sha256']),(seed,rows,digest))
            self.assertEqual(set(before['workers']),PATHS)
            for path,groups in before['workers'].items():
                self.assertEqual(set(groups),set(STEPS))
                for step,g in groups.items():
                    missing = n if path=='cobol' else int(path=='c' and bool(seed))
                    counts = {'exact':n-missing} if n>missing else {}
                    if missing:
                        counts['control:replay:error' if step in STEPS[3:] else 'replay:error'] = missing
                    self.assertEqual(g['counts'],counts)
            after = report('dependent-decimal'+suffix)
            for k in ('seed','sha256','examples','hegeltest','libhegel'):
                self.assertEqual(before[k],after[k])
            self.assertEqual(set(after['workers']),PATHS)
            for path,groups in after['workers'].items():
                if path=='cobol':
                    self.assertEqual(groups,{s:dict(counts={'exact':n}) for s in STEPS})
                else:
                    self.assertEqual(groups,before['workers'][path])
            if cmd := os.getenv('COBOL_WORKER'):
                self.assertEqual(measure(cmd,histories),{s:dict(counts={'exact':n}) for s in STEPS})
        self.assertEqual((len(inputs),len(controls),len(controls-inputs)),(102,51,34))

    def test_no_credit_for_unconditional_error_or_stale_event(self):
        _,q,r = campaign(0)[1][0][-1]
        _,expected = r['control']
        good = dict(event=expected['trace'][0],blob=expected['result']['blob'])
        error = dict(error='stale')
        for responses,category in [([error,error],'control:replay:error'),
                                   ([good,good],'accepted-stale'),
                                   ([good,dict(good,**error)],'accepted-stale'),
                                   ([good,error],None)]:
            with patch('affine_history.request',side_effect=responses):
                self.assertEqual((check_step(None,q,r) or {}).get('category'),category)

    def test_mutations(self):
        data = report('dependent-decimal-control')
        self.assertEqual(data['sha256'],report('dependent-decimal')['sha256'])
        for path,misses in [('low',{'below'}),('high',{'above','singleton'})]:
            for step in STEPS:
                group = data['workers'][path][step]
                self.assertEqual(group['counts'],{'accepted-stale' if step in misses else 'exact':8})
                if step in misses:
                    self.assertEqual(group['first']['difference']['response']['event']['verdict'],'pass')

    def test_retained(self):
        for module,seeds in [(dependent_history,[1479001,1479137]),
                             (dependent_switch,[1513101,1513257,0]),
                             (dependent_failure,[1515101,1515257,0]),
                             (dependent_gate,[1516101,1516257,0]),
                             (dependent_width,[1517101,1517257,0]),
                             (dependent_round,[1518101,1518257,0])]:
            for seed,suffix in zip(seeds,['','-fresh','-edge']):
                name = module.__name__.replace('_','-')+suffix
                previous,update = report(name),report('cobol-'+name)
                for k in ('seed','examples','sha256','hegeltest','libhegel'):
                    self.assertEqual(previous[k],update[k])
                groups = update['workers']['cobol']
                self.assertEqual(set(groups),set(next(iter(previous['workers'].values()))))
                for step,g in groups.items():
                    category = ('worker' if step in ('single','scheduled','before_copy','copy','filtered','search')
                                else 'exact')
                    self.assertEqual(g['counts'],{category:len(update['examples'])},(name,step))
                if cmd := os.getenv('COBOL_WORKER'):
                    _,histories,digest = module.campaign(seed)
                    self.assertEqual(digest,update['sha256'])
                    self.assertEqual(measure(cmd,histories),groups)
        replay = report('dependent-decimal-replay')
        self.assertTrue(replay['exact_blob'])
        name = 'dependent-failure-history.json'
        self.assertEqual(replay['sources'],{name:hashlib.sha256((DIRECTORY/name).read_bytes()).hexdigest()})
        self.assertEqual(replay['workers'],{'cobol':dict(changed=9,replays=9,skipped=0)})
