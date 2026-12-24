"""Require exact success on the control before crediting a stale replay."""
import os
import unittest
from unittest.mock import patch

from affine_history import check_step, measure
from dependent_decimal import campaign, public
from test_dependent_switch import key
from test_masked_distance import PATHS
from test_wide_replay import report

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
