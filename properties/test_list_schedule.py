from copy import deepcopy
import json
import unittest

from list_schedule import campaign, validate
from test_wide_replay import report


class ListSchedule(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.initial = campaign(1477001)

    def test_faults(self):
        _, histories, _ = self.initial
        _, request, result = histories[0][2]
        p, budget = request['program'], request['budget']
        for fault in ('force', 'value', 'filter', 'budget'):
            trace = deepcopy(result['trace'])
            if fault == 'force':
                trace[0]['choice_nodes'][0]['was_forced'] = False
            elif fault == 'value':
                trace[0]['choice_nodes'][1]['value'] += 1
            elif fault == 'filter':
                next(e for e in trace if e['verdict'] == 'reject')['verdict'] = 'pass'
            else:
                trace.pop()
            with self.assertRaises(ValueError):
                validate(p, trace, budget)

    def test_reports(self):
        distinct = set()
        for suffix in ('-before', '-raw', '', '-fresh'):
            data = report('list-schedule'+suffix)
            fresh = suffix == '-fresh'
            seed = 1477119 if fresh else 1477001
            rows, histories, digest = campaign(seed) if fresh else self.initial
            self.assertEqual((data['seed'], data['examples'], data['sha256']), (seed, rows, digest))
            self.assertEqual(set(data['workers']), {'lua', 'java', 'python', 'python-frontend', 'c'})
            for worker, groups in data['workers'].items():
                self.assertEqual(set(groups), set('fixed variable filtered full cut reopen repair omit'.split()))
                for step, group in groups.items():
                    replay = step not in ('fixed', 'variable', 'filtered')
                    counts = {'exact': 12}
                    if worker == 'c' or (suffix == '-before' and worker == 'lua'):
                        counts = {'replay:error' if replay else 'worker': 12}
                    elif suffix == '-before' and worker == 'java' and step == 'filtered':
                        counts = {'worker': 12}
                    elif suffix == '-raw' and worker == 'lua' and replay:
                        errors = 11 if step == 'full' else 9
                        counts = {'exact': 12-errors, 'replay:envelope': errors}
                    self.assertEqual(group['counts'], counts)
                    self.assertEqual('first' in group, counts != {'exact': 12})
            distinct.update(json.dumps(r, sort_keys=True) for h in histories for _, r, _ in h)
        self.assertEqual(len(distinct), 184)

    def test_retained(self):
        for name, previous in [('list-prefix', 'list-prefix-main'), ('variable-markers', 'variable-markers'),
                               ('list-prefix-fresh', 'list-prefix-fresh'),
                               ('variable-markers-fresh', 'variable-markers-fresh')]:
            data = report('lua-'+name)
            self.assertEqual(data['sha256'], report(previous)['sha256'])
            groups = data['workers']['lua']
            self.assertEqual(len(groups), 9)
            for group in groups.values():
                self.assertEqual(group, dict(matched=48, different=0, untested=0))
        self.assertEqual(report('lua-list-markers')['workers']['lua'], dict(errors={}, matched=21))
        for field in ('sha256', 'workers'):
            self.assertEqual(report('lua-scalar-edges-list')[field], report('lua-scalar-edges')[field])

    def test_matrix_witnesses(self):
        matrix = report('matrix')
        saved = report('list-matrix-regressions')
        for worker, total, differences in [('java', 48, 22), ('lua', 36, 12)]:
            old = saved[worker]
            self.assertEqual(len(old['inputs']), total)
            self.assertEqual(sum(g['differences'] for g in old['families'].values()), differences)
            for index, case in old['inputs'].items():
                self.assertEqual(case, matrix['inputs'][int(index)])
                family = case['family']
                self.assertIn(family, old['families'])
                self.assertEqual(matrix['workers'][worker][family]['matched'], 6)
