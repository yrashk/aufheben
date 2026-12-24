import json
from pathlib import Path
import unittest

import float_product as law

STEPS = 'tie suffix widen nested prefix zero integer skip lower upper'.split()


class FloatProduct(unittest.TestCase):
    def test_reports(self):
        seen = set()
        for suffix, seed in [('',1589101),('-fresh',1589259)]:
            rows, cases, digest = law.campaign(seed)
            seen.update(json.dumps(r,sort_keys=True) for r in rows)
            report = json.loads(Path(f'reports/float-product{suffix}.json').read_text())
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            observed = json.loads(Path(f'reports/float-product-observed/float-product{suffix}.json').read_text())
            self.assertEqual(report['workers'], dict(observed['workers'],java=report['workers']['java']))
            self.assertEqual(observed['sha256'],digest)
            self.assertEqual(len(report['workers']),15)
            for name, groups in report['workers'].items():
                self.assertEqual(list(groups),STEPS)
                for step, group in groups.items():
                    match = name=='python' or (name=='python-frontend' and step not in ('nested','prefix'))
                    self.assertEqual(group['counts'],{'exact' if match else 'replay:error':12})
                    if name=='java':
                        self.assertIn('ClassCastException',group['first']['difference']['error'])
                        apparent = 'exact' if step in ('tie','nested','zero','skip') else 'replay:event'
                        self.assertEqual(observed['workers'][name][step]['counts'],{apparent:12})
        self.assertGreaterEqual(len(seen),20)

    def test_short_circuit(self):
        steps = {name:(req,run['trace'][0]) for name,req,run in law.probes(0,True,False,1,1,53)}
        self.assertEqual(steps['tie'][0]['blob'],'AAIAAAACAAAAEAAA8D8BAQ==')
        self.assertEqual(len({steps[k][0]['blob'] for k in ['tie','suffix','widen','prefix','nested']}),1)
        self.assertEqual([k for k,(_,event) in steps.items() if event['verdict']=='fail'],
                         ['tie','nested','zero','skip'])
        # Rejecting the whole product for any NaN loses skip. Assuming
        # unordered fields compare equal incorrectly retains both ties.
        self.assertEqual(len({steps[k][0]['blob'] for k in ['skip','lower','upper']}),1)
        req, event = steps['integer']
        self.assertEqual(event['verdict'],'pass')
        self.assertEqual(float(req['program']['fail_at'][0]),float(2**53))
        self.assertLess(2**53,req['program']['fail_at'][0])
