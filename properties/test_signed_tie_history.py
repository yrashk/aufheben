from copy import deepcopy
import hashlib
import json
import unittest

from recheck import cases, restore_seed
from signed_tie_history import campaign, validate
from signed_tie_public import run
from test_wide_replay import DIRECTORY, report


class SignedTie(unittest.TestCase):
    def test_campaigns(self):
        steps = {'positive', 'negative', 'exclude', 'replay', 'repair', 'opposite'}
        paths = {'lua', 'python', 'python-frontend', 'java', 'kotlin', 'racket'}
        distances, distinct = set(), set()
        for seed, suffix in [(1484001, ''), (1484153, '-fresh')]:
            rows, histories, digest = campaign(seed)
            distances.update(r['distance'] for r in rows)
            for history in histories:
                distinct.update(json.dumps(req, sort_keys=True) for _, req, _ in history)
            for tag in ([suffix] if suffix else ['-before', '', '-control']):
                data = report('signed-tie-history'+tag)
                self.assertEqual((data['seed'], data['examples'], data['sha256']), (seed, rows, digest))
                self.assertEqual(set(data['workers']), {'kotlin-negative'} if tag == '-control' else paths)
                for worker, groups in data['workers'].items():
                    self.assertEqual(set(groups), steps)
                    for step, group in groups.items():
                        counts = {'exact': 12}
                        if step in ('positive', 'negative', 'exclude'):
                            if tag == '-before' and worker == 'kotlin':
                                counts = {'worker': 12}
                            if tag == '-control':
                                counts = ({'shrink:.choice_nodes': 12} if step == 'exclude' else
                                          {'shrink:.choice_nodes': 4, 'shrink:.accepted': 8})
                        self.assertEqual(group['counts'], counts)
            public = run(seed)
            self.assertEqual(public, report('signed-tie-public'+suffix))
            self.assertEqual(public['subsets'], {s: dict(exact=12, total=12) for s in steps})
        self.assertEqual(distances, set(range(1, 6)))
        self.assertEqual(len(distinct), 144)

    def test_semantics(self):
        _, histories, _ = campaign(1484001)
        _, req, result = histories[0][0]
        for change in [dict(accepted=False), dict(draws=[0]), dict(verdict='pass')]:
            altered = deepcopy(result)
            next(e for e in altered['trace'] if e.get('accepted')).update(change)
            with self.assertRaises(ValueError):
                validate(req['program'], altered)
        altered = deepcopy(result)
        altered['result']['draws'] = [0]
        with self.assertRaises(ValueError):
            validate(req['program'], altered)

    def test_existing_laws(self):
        for name, count in [('anchored', 16), ('affine', 17), ('filtered', 12)]:
            for suffix in ['-before', '', '-fresh']:
                main = report(name+'-history'+('' if suffix == '-before' else suffix))
                saved = report('kotlin-'+name+'-history'+suffix)
                self.assertEqual(main['sha256'], saved['sha256'])
                groups = saved['workers']['kotlin']
                self.assertEqual(set(groups), set(main['workers']['java']))
                for step, group in groups.items():
                    blocked = suffix == '-before' and not step.endswith(('short','repair','replay'))
                    self.assertEqual(group['counts'], {'worker' if blocked else 'exact': count})

    def test_regressions(self):
        before = report('kotlin-scalar-recheck-before')
        after = report('kotlin-scalar-recheck')
        self.assertEqual(before['sources'], after['sources'])
        self.assertEqual(sum(g['errors'] for g in before['workers']['kotlin'].values()), 508)
        distinct = set()
        for name, meta in after['sources'].items():
            raw = (DIRECTORY/name).read_bytes()
            self.assertEqual(hashlib.sha256(raw).hexdigest(), meta['sha256'])
            requests = list(cases(json.loads(raw), None))
            self.assertEqual(len(requests), meta['count'])
            distinct.update(json.dumps(restore_seed(req), sort_keys=True) for _, req in requests)
            self.assertEqual(after['workers']['kotlin'][name],
                             dict(matched=len(requests), errors=0, differences=0))
        self.assertEqual(len(distinct), 771)
        for seed in (1484197, 1484279):
            data = report(f'kotlin-scalar-{seed}')
            self.assertEqual(data['seed'], seed)
            self.assertEqual(len({b['family'] for b in data['batches']}), 10)
            for b in data['batches']:
                self.assertEqual((len(b['inputs']), b['failures'], b['findings']), (20, 0, []))
                self.assertGreater(len({x['budget'] for x in b['inputs']}), 1)
