from copy import deepcopy
import json
import unittest

import list_shrink_public
import pair_filter_edges
from pair_health_history import campaign, probes, validate
from test_wide_replay import report


class PairHealth(unittest.TestCase):
    def test_campaigns(self):
        seen = set()
        steps = {'strict', 'late', 'partial', 'empty', 'blocked', 'replay', 'repair'}
        cohort = {'c', 'java', 'kotlin', 'lua', 'python', 'python-frontend', 'racket'}
        lengths = set()
        for seed, suffix in [(1488001, ''), (1488127, '-fresh')]:
            rows, histories, digest = campaign(seed)
            for history in histories:
                seen.update(json.dumps(req, sort_keys=True) for _, req, _ in history)
                lengths.add(len(history[2][2]['trace']))
            for tag in ([suffix] if suffix else ['', '-before', '-control']):
                data = report('pair-health-history'+tag)
                self.assertEqual((data['seed'], data['examples'], data['sha256']), (seed, rows, digest))
                self.assertEqual(set(data['workers']), {'c-early'} if tag == '-control' else cohort)
                for worker, groups in data['workers'].items():
                    self.assertEqual(set(groups), steps)
                    for step, group in groups.items():
                        category = 'exact'
                        if tag == '-before' and worker in ('c','java') and step in ('blocked','empty'):
                            category = 'worker'
                        if tag == '-control':
                            if step in ('partial','empty'):
                                category = 'length'
                            if step == 'strict':
                                category = 'length:rust:filter_too_much:candidate:filter_too_much'
                        self.assertEqual(group['counts'], {category: 6})
            public = list_shrink_public.run('health', seed)
            self.assertEqual(public, report('list-health-public'+suffix))
            self.assertEqual(public['subsets'], {s: dict(exact=6, total=6) for s in steps})
        self.assertEqual(len(seen), 77)
        self.assertEqual(lengths, {560, 661})

    def test_stopping_points(self):
        runs = {name: (req, result) for name, req, result in probes(0,127,149,9,3,3)}
        for name, length in [('strict',51), ('partial',560), ('empty',459)]:
            req, run = runs[name]
            self.assertEqual(len(run['trace']), length)
            for delta in (-1, 1):
                changed = deepcopy(run)
                if delta < 0:
                    changed['trace'].pop()
                else:
                    changed['trace'].append(run['trace'][-1])
                with self.assertRaises(ValueError):
                    validate(req['program'], req['budget'], changed)
        req, run = runs['late']
        self.assertEqual(run['trace'][75]['draws'], [[94,55]])
        self.assertEqual(run['result']['draws'], [[22,127]])
        with self.assertRaises(ValueError):
            validate(dict(req['program'], suppress_filter=False), req['budget'], run)

    def test_signed_windows(self):
        rows, histories, digest = pair_filter_edges.campaign(0)
        self.assertEqual([sum(h[i][2]['result']['status']=='fail' for h in histories)
                          for i in range(3)], [0,12,10])
        for suffix in ('-before',''):
            data = report('pair-filter-edges'+suffix)
            self.assertEqual((data['seed'], data['examples'], data['sha256']), (0, rows, digest))
            self.assertEqual(set(data['workers']), {'c','java'})
            for groups in data['workers'].values():
                self.assertEqual(set(groups), {'inside','left','right'})
                for name, group in groups.items():
                    matched = not suffix and name == 'inside'
                    self.assertEqual(group['counts'], {'exact' if matched else 'worker': 16})
                    if not matched:
                        self.assertIn('unsupported', group['first']['difference']['error'].lower())

    def test_pair_regressions(self):
        for seed in (1488187, 1488397):
            for worker in ('c','java'):
                data = report(f'{worker}-health-pairs-{seed}')
                self.assertEqual(data['seed'], seed)
                self.assertEqual({b['family'] for b in data['batches']},
                                 {'fixed-pair-'+x for x in ('window','sum','wide','bytes')})
                for b in data['batches']:
                    self.assertEqual((len(b['inputs']), b['failures'], b['findings']), (16, 0, []))
                    self.assertGreater(len({r['budget'] for r in b['inputs']}), 1)
