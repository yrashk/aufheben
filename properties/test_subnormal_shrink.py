"""Guard raw midpoint decisions, the improvement limit and per-path drift."""
import copy
import json
from pathlib import Path
import unittest

from conformance import compare
import subnormal_limit
import subnormal_shrink

GUARDED = {'python','python-frontend','lua','kotlin'}
OTHERS = {'ada','fortran','cobol','pascal','c','java','go','cpp','cpp-adapted','racket','typescript'}


class SubnormalShrink(unittest.TestCase):
    def test_reports(self):
        for seed,suffix in [(1609101,''),(1609259,'-fresh')]:
            for law,slug,n in [(subnormal_shrink,'subnormal-shrink',12),
                               (subnormal_limit,'subnormal-limit-guard',1)]:
                rows,cases,digest = law.campaign(seed)
                report = json.loads(Path(f'reports/{slug}{suffix}.json').read_text())
                self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
                self.assertEqual(set(report['workers']),GUARDED | OTHERS)
                for history in cases:
                    self.assertEqual([name for name,_,_ in history],law.STEPS)
                for worker,groups in report['workers'].items():
                    self.assertEqual(list(groups),law.STEPS)
                    for key,group in groups.items():
                        self.assertEqual(sum(group['counts'].values()),n)
                        if worker in GUARDED:
                            if key=='limit':
                                self.assertIn('overrun501',group['first']['difference']['error'])
                            else:
                                self.assertEqual(group['counts'],{'exact':n})
                if law is subnormal_shrink:
                    self.assertEqual({r['negative'] for r in rows},{True,False})
                    self.assertTrue({1,2,22}<={r['power'] for r in rows})
                else:
                    expected = cases[0][0][2]
                    mutant = copy.deepcopy(expected)
                    del mutant['trace'][-2]
                    self.assertIsNotNone(compare(expected,mutant))

    def test_reruns(self):
        for suffix in ('','-fresh'):
            for slug,after,n in [('subnormal-limit-guard','subnormal-limit',1),
                                 ('subnormal-shrink','subnormal-shrink-reduced',12)]:
                old,new = [json.loads(Path(f'reports/{s}{suffix}.json').read_text()) for s in (slug,after)]
                for key in ('seed','sha256','examples','hegeltest','libhegel'):
                    self.assertEqual(old[key],new[key])
                self.assertEqual(set(old['workers']),set(new['workers']))
                for worker,groups in new['workers'].items():
                    before = old['workers'][worker]
                    self.assertEqual(list(groups),list(before))
                    if worker in GUARDED | {'c'}:
                        for step,row in groups.items():
                            self.assertEqual(row['counts'],{'exact':n},(worker,step))
                    else:
                        self.assertEqual(before,groups,worker)
        old,new = [json.loads(Path(f'reports/c-floats{s}.json').read_text())['laws']
                   for s in ('','-reduced')]
        self.assertEqual(old.keys(),new.keys())
        restored = 0
        for name,batch in old.items():
            for key in ('seed','sha256','replay'):
                self.assertEqual(batch[key],new[name][key])
            for step,count in batch['counts'].items():
                current = new[name]['counts'][step]
                if step in batch['replay']:
                    self.assertEqual(count,current)
                else:
                    self.assertEqual(current,{'exact':count['worker']})
                    restored += count['worker']
        self.assertEqual(restored,240)

    def test_midpoint_mutant(self):
        _,_,run = next(subnormal_shrink.probes(1,False,2,0))
        mutant = copy.deepcopy(run)
        trial = mutant['trace'][-2]
        self.assertEqual((trial['verdict'],trial['accepted']),('fail',False))
        trial['accepted'] = True
        self.assertEqual(compare(run,mutant)['category'],'shrink:.accepted')
