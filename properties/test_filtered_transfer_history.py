from copy import deepcopy
import json
import unittest

import list_shrink_public
from filtered_transfer_history import campaign, validate
from test_wide_replay import report


class FilteredTransfer(unittest.TestCase):
    def test_campaigns(self):
        steps = {'exact', 'widen', 'replay', 'repair'}
        cohort = {'lua', 'java', 'racket', 'kotlin', 'python', 'python-frontend'}
        seen = set()
        for seed, suffix in [(1486001, ''), (1486127, '-fresh')]:
            rows, histories, digest = campaign(seed)
            self.assertEqual({r['program']['multiple_of'] for r in rows}, {2,3,4})
            self.assertEqual({r['program']['maximum'] for r in rows}, {3,4,5})
            for history in histories:
                seen.update(json.dumps(req, sort_keys=True) for _, req, _ in history)
            for tag in ([suffix] if suffix else ['-before', '', '-control']):
                saved = report('filtered-transfer-history'+tag)
                self.assertEqual((saved['examples'], saved['seed'], saved['sha256']), (rows, seed, digest))
                self.assertEqual(set(saved['workers']), {'lua-first'} if tag == '-control' else cohort)
                for path, groups in saved['workers'].items():
                    self.assertEqual(set(groups), steps)
                    for step, group in groups.items():
                        counts = {'exact': 8}
                        if tag == '-before' and path in ('lua', 'java') and step in ('exact','widen'):
                            counts = {'worker': 8}
                        if tag == '-control' and step == 'widen':
                            counts = {'generate:.verdict': 4, 'shrink:.verdict': 3, 'shrink:.accepted': 1}
                        self.assertEqual(group['counts'], counts)
            public = list_shrink_public.run('filtered', seed)
            self.assertEqual(public, report('list-filtered-public'+suffix))
            self.assertEqual(set(public['subsets']), steps)
            for step, result in public['subsets'].items():
                n = 7 if suffix and step in ('replay', 'repair') else 8
                self.assertEqual(result, dict(exact=n, total=n))
        self.assertEqual(len(seen), 58)

    def test_witness(self):
        _, histories, _ = campaign(1486001)
        _, req, result = histories[0][1]
        trace = result['trace']
        self.assertEqual(sum(e['phase'] == 'shrink' and e['verdict'] == 'reject' for e in trace), 61)
        self.assertEqual(sum(e['verdict'] == 'interrupted' for e in trace), 57)
        self.assertEqual(trace[17]['draws'], [[4,3,0,0]])
        self.assertEqual(result['result']['draws'], [[2,7]])
        for change in [dict(accepted=True), dict(verdict='fail')]:
            changed = deepcopy(result)
            changed['trace'][17].update(change)
            with self.assertRaises(ValueError):
                validate(req['program'], changed)
        changed = deepcopy(result)
        changed['result']['draws'] = [[3,6]]
        with self.assertRaises(ValueError):
            validate(req['program'], changed)

    def test_lua_history(self):
        for name in ('cap', 'transfer'):
            for suffix in ('', '-fresh'):
                slug = 'list-'+name+'-history'+suffix
                main, new = report(slug), report('lua-'+slug)
                self.assertEqual(main['sha256'], new['sha256'])
                self.assertEqual(new['workers']['lua'], main['workers']['kotlin'])
        for suffix in ('recheck', 'reductions'):
            main = report('kotlin-list-shrink-'+suffix)
            new = report('lua-list-shrink-'+suffix)
            self.assertEqual(main['sources'], new['sources'])
            self.assertEqual(new['workers']['lua'], main['workers']['kotlin'])
        before = report('lua-list-shrink-recheck-before')
        self.assertEqual(before['sources'], report('lua-list-shrink-recheck')['sources'])
        self.assertEqual(sum(g['errors'] for g in before['workers']['lua'].values()), 532)
        for seed in (1486187, 1486397):
            data = report(f'lua-list-shrink-{seed}')
            self.assertEqual(data['seed'], seed)
            self.assertEqual(len({b['family'] for b in data['batches']}), 12)
            for batch in data['batches']:
                self.assertEqual((len(batch['inputs']), batch['failures'], batch['findings']), (16, 0, []))
                self.assertGreater(len({r['budget'] for r in batch['inputs']}), 1)
