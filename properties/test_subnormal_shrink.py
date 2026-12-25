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

    def test_midpoint_mutant(self):
        _,_,run = next(subnormal_shrink.probes(1,False,2,0))
        mutant = copy.deepcopy(run)
        trial = mutant['trace'][-2]
        self.assertEqual((trial['verdict'],trial['accepted']),('fail',False))
        trial['accepted'] = True
        self.assertEqual(compare(run,mutant)['category'],'shrink:.accepted')
