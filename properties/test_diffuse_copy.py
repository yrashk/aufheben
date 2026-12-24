import hashlib
import json
import unittest
from copy import deepcopy

from diffuse_copy import campaign, transferred, values
from diffuse_copy_public import run
from recheck import cases, restore_seed
from test_wide_replay import DIRECTORY, report


class DiffuseCopy(unittest.TestCase):
    def test_law(self):
        paths = {'c', 'cobol', 'kotlin', 'java', 'racket', 'lua', 'python', 'python-frontend'}
        steps = {'copy', 'constant', 'cut', 'flat'}
        unique = set()
        for seed, suffix in [(1496001, ''), (1496133, '-fresh')]:
            rows, histories, digest = campaign(seed)
            self.assertEqual({values(h[0][2]['trace'][9])[0] == 65535 for h in histories}, {True, False})
            for row, history in zip(rows, histories, strict=True):
                unique.update(json.dumps(q, sort_keys=True) for _, q, _ in history)
                trace = history[0][2]['trace']
                for delta in (1, 2):
                    broken = deepcopy(trace)
                    start = 3 if values(trace[9])[0] == 65535 else 0
                    node = broken[10]['choice_nodes'][start+delta]
                    node['value'] = not node['value'] if delta == 1 else node['value'] - 1
                    self.assertFalse(transferred(broken, row['width']))
            for tag in ([suffix] if suffix else ['-before', '', '-control']):
                data = report('diffuse-copy'+tag)
                self.assertEqual((data['seed'], data['examples'], data['sha256']), (seed, rows, digest))
                self.assertEqual(set(data['workers']), {'center', 'unforced'} if tag == '-control' else paths)
                for key, groups in data['workers'].items():
                    self.assertEqual(set(groups), steps)
                    for name, group in groups.items():
                        expected = {'exact': 10}
                        if tag == '-before' and key == 'c':
                            expected = {'worker': 10}
                        if name in ('copy', 'constant'):
                            if tag == '-before' and key == 'kotlin':
                                expected = {'exact': 3, 'generate:.choice_nodes': 7}
                            if tag == '-control':
                                expected = {'generate:.choice_nodes': 10}
                                diff = group['first']['difference']
                                slot = 4 if key == 'unforced' else 5
                                self.assertEqual((diff['call'], diff['field']), (10, f'.choice_nodes[{slot}].value'))
                        self.assertEqual(group['counts'], expected)
            public = run(seed)
            self.assertEqual(public, report('diffuse-copy-public'+suffix))
            self.assertEqual(public['subsets'], {s: dict(exact=10, total=10) for s in steps})
            c = report('c-diffuse-tuple'+suffix)
            self.assertEqual(c['sha256'], report('diffuse-tuple'+suffix)['sha256'])
            self.assertEqual(c['workers']['c'], {s: dict(counts={'exact': 10}) for s in ('following','nested')})
        self.assertEqual(len(unique), 80)

    def test_rechecks(self):
        for slug, total in [('product-copy-recheck', 514), ('product-copy-minimum-recheck', 1)]:
            data = report(slug)
            distinct = set()
            for name, source in data['sources'].items():
                raw = (DIRECTORY/name).read_bytes()
                self.assertEqual(hashlib.sha256(raw).hexdigest(), source['sha256'])
                requests = list(cases(json.loads(raw), None))
                self.assertEqual(len(requests), source['count'])
                distinct.update(json.dumps(restore_seed(q), sort_keys=True) for _, q in requests)
                for key in ('c', 'kotlin'):
                    self.assertEqual(data['workers'][key][name],
                                     dict(matched=len(requests), errors=0, differences=0))
            self.assertEqual(len(distinct), total)
        diff = data['workers']['kotlin-67af36e9']['product-copy-minimum.json']['difference']
        self.assertEqual((diff['call'], diff['field'], diff['rust'], diff['candidate']),
                         (10, '.choice_nodes[3].value', 2, 1))
        for seed in (1496187, 1496397):
            c = report(f'c-copy-{seed}')
            self.assertEqual(c, report(f'kotlin-copy-{seed}'))
            self.assertEqual(c['seed'], seed)
            self.assertEqual([b['family'] for b in c['batches']], ['tuple-copies', 'affine-copies'])
            for b in c['batches']:
                self.assertEqual((len(b['inputs']), b['failures'], b['findings']), (32, 0, []))
                self.assertGreater(len({q['budget'] for q in b['inputs']}), 1)
