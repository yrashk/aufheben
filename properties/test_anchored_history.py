from copy import deepcopy
import json
import unittest

from anchored_history import campaign, validate
from conformance import compare
from recording_widths import probes, scalar_edges, summary
from test_wide_replay import report


class AnchoredHistory(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.initial = campaign(1476001)

    def test_faults(self):
        _, cases, _ = self.initial
        runs = {name: (request, run) for name, request, run in cases[0]}
        for name, raw in [('lower', 3), ('upper', -3), ('lower_60', 2**60+3)]:
            request, run = runs[name]
            self.assertEqual(run['trace'][-1]['choice_nodes'][0]['value'], raw)
            for fault in ('anchor', 'adoption', 'rejection'):
                mutated = deepcopy(run)
                trace = mutated['trace']
                if fault == 'anchor':
                    trace[-1]['choice_nodes'][0]['value'] += 1
                elif fault == 'adoption':
                    next(e for e in trace if e.get('accepted'))['accepted'] = False
                else:
                    next(e for e in trace if e['phase'] == 'shrink'
                         and e['verdict'] == 'reject')['verdict'] = 'pass'
                with self.assertRaises(ValueError):
                    validate(request['program'], mutated)
                self.assertTrue(compare(run, mutated))

    def test_reports(self):
        distinct = set()
        for suffix, seed in [('-before', 1476001), ('', 1476001), ('-fresh', 1476137)]:
            data = report('anchored-history'+suffix)
            rows, cases, digest = self.initial if seed == 1476001 else campaign(seed)
            self.assertEqual((data['seed'], data['examples'], data['sha256']), (seed, rows, digest))
            self.assertEqual({r['divisor'] for r in rows}, {2, 3, 5})
            self.assertEqual(set(data['workers']), {'lua', 'java', 'c', 'python', 'python-frontend'})
            names = {name for name, *_ in cases[0]}
            self.assertEqual(len(names), 18)
            for key, results in data['workers'].items():
                self.assertEqual(results.keys(), names)
                for name, result in results.items():
                    blocked = suffix == '-before' and key == 'lua' and not name.endswith(('_repair', '_replay'))
                    self.assertEqual(result['counts'], {'worker' if blocked else 'exact': 16})
                    self.assertEqual('first' in result, blocked)
            if suffix != '-before':
                for history in cases:
                    distinct.update(json.dumps(req, sort_keys=True) for _, req, _ in history)
        self.assertEqual(len(distinct), 558)

    def test_scalar_envelopes(self):
        items = list(probes(scalar_edges()))
        self.assertEqual(len(items), 90)
        self.assertEqual(list(scalar_edges('positive')) + list(scalar_edges('negative')),
                         list(scalar_edges()))
        for suffix in ('-before', ''):
            data = report('lua-scalar-edges'+suffix)
            for k, v in summary(items).items():
                self.assertEqual(data[k], v)
            for name, sign in [('scalar-positive', 1), ('scalar-negative', -1)]:
                group = data['workers']['lua'][name]
                self.assertEqual(group['event'] + group['error'], 0)
                self.assertEqual(group['envelope'], 7 if suffix else 0)
                self.assertEqual(group['exact'], 38 if suffix else 45)
                if suffix:
                    i = group['first']['envelope']['index']
                    self.assertEqual(items[i][2]['lo'], sign * 2**56)

    def test_lua_previous_laws(self):
        for name, total in [('filtered-history', 108), ('filtered-history-fresh', 108),
                            ('affine-history', 85), ('affine-history-fresh', 85)]:
            data = report('lua-'+name)
            previous = report(name)
            self.assertEqual(data['sha256'], previous['sha256'])
            self.assertEqual(sum(r['counts']['exact'] for r in data['workers']['lua'].values()), total)
        scalar = report('lua-scalar-matrix')
        self.assertEqual(scalar['sha256'], report('scalar-tapes-after')['sha256'])
        self.assertEqual(scalar['workers']['lua']['matched'], scalar['counts'])
