"""Keep distant and consecutive-integer cutoff results independently scored."""
import json
import os
import unittest

from affine_history import measure
from cdf_distant import campaign
from cdf_window import histories
from filtered_precision_public import run
from test_masked_distance import PATHS
from test_wide_replay import report


class Distant(unittest.TestCase):
    def test_grid(self):
        distinct = set()
        for seed, tag in [(1506101,''), (1506257,'-fresh')]:
            rows, cases, digest = campaign(seed)
            self.assertEqual({(abs(r['lo']).bit_length()-1, r['lo'] < 0) for r in rows},
                             {(i, sign) for i in range(53, 60) for sign in (False, True)})
            distinct.update(json.dumps(q,sort_keys=True) for h in cases for _,q,_ in h)
            names = {n for n,*_ in cases[0]}
            public = run(seed, distant=True)
            self.assertEqual(public, report('cdf-distant-public'+tag))
            self.assertEqual(public['subsets'], {n:dict(exact=14,total=14) for n in names})
            for suffix in ('-before', ''):
                data = report('cdf-distant'+suffix+tag)
                self.assertEqual((data['seed'], data['examples'], data['sha256']), (seed, rows, digest))
                self.assertEqual(set(data['workers']), PATHS)
                for key, groups in data['workers'].items():
                    self.assertEqual(set(groups), names)
                    for n, g in groups.items():
                        refused = suffix and key == 'cobol' and n not in ('replay','repair')
                        self.assertEqual(g['counts'], {'worker' if refused else 'exact':14})
            if cmd := os.getenv('MASKED_COBOL'):
                self.assertEqual(measure(cmd,cases),data['workers']['cobol'])
            if not tag:
                control = report('cdf-distant-control')
                self.assertEqual(control['sha256'], digest)
                for key in ('stride','uniform'):
                    for name in names:
                        expected = {'exact':14}
                        if name in ('raw','mapped'):
                            expected = ({'exact':7,'shrink:.choice_nodes':7} if key == 'stride'
                                        else {'generate:.choice_nodes':14})
                        elif name == 'short' and key == 'uniform':
                            expected = {'exact':1,'generate:.choice_nodes':13}
                        self.assertEqual(control['workers'][key][name]['counts'],expected)
        self.assertEqual(len(distinct),224)
        for seed, tag in [(1502107,''), (1502281,'-fresh')]:
            _, cases, digest = histories(seed)
            self.assertEqual(report('cdf-window'+tag)['sha256'],digest)
            distinct.update(json.dumps(q,sort_keys=True) for h in cases for _,q,_ in h)
        self.assertEqual(len(distinct),448)
