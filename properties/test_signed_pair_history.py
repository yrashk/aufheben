from copy import deepcopy
import hashlib
import json
import shlex
import sys
import unittest

import list_shrink_public
from affine_history import measure
from differential import SALT_ORDER, SIGNED_PAIRS, draw, h
from pair_filter_history import validate
from signed_pair_history import campaign
from test_wide_replay import DIRECTORY, report


MATCHED = {'java', 'kotlin', 'python', 'python-frontend', 'racket'}


def counts(worker, tag, step):
    if step in ('repair', 'replay'):
        return {'exact': 10}
    if worker == 'c' or (worker == 'java' and tag == '-before'):
        return {'worker': 10}
    if step == 'short':
        return {'exact': 10}
    if worker == 'lua':
        return {'worker': 10}
    if tag == '-before':
        return {'python': {'shrink:.choice_nodes': 9, 'exact': 1},
                'python-frontend': {'unreported:.draws': 10},
                'kotlin': {'worker': 10}, 'racket': {'length': 10}}[worker]
    if tag == '-control':
        return {'shrink:.accepted': 8, 'shrink:.choice_nodes': 1, 'exact': 1}
    return {'exact': 10}


class SignedPair(unittest.TestCase):
    def test_histories(self):
        seen = set()
        steps = {'raw', 'short', 'filtered', 'wide', 'replay', 'repair'}
        for seed, suffix in [(1490001, ''), (1490127, '-fresh')]:
            rows, histories, digest = campaign(seed)
            self.assertEqual(len(rows), 10)
            for history in histories:
                seen.update(json.dumps(req, sort_keys=True) for _, req, _ in history)
            for tag in ([suffix] if suffix else ['', '-before', '-control']):
                data = report('signed-pair-history'+tag)
                self.assertEqual((data['seed'], data['examples'], data['sha256']), (seed, rows, digest))
                expected = {'no-transfer'} if tag == '-control' else MATCHED | {'c', 'lua'}
                self.assertEqual(set(data['workers']), expected)
                for worker, groups in data['workers'].items():
                    self.assertEqual(set(groups), steps)
                    for step, group in groups.items():
                        self.assertEqual(group['counts'], counts(worker, tag, step))
            current = report('signed-pair-history'+suffix)['workers']
            for worker, script in [('python', 'worker.py'), ('python-frontend', 'frontend_worker.py')]:
                path = DIRECTORY.parents[1] / 'implementations' / 'python' / script
                command = shlex.join([sys.executable, '-S', str(path)])
                self.assertEqual(measure(command, histories), current[worker])
            public = list_shrink_public.run('signed', seed)
            self.assertEqual(public, report('list-signed-public'+suffix))
            self.assertEqual(public['subsets'], {s: dict(exact=10, total=10) for s in steps})
        self.assertEqual(len(seen), 108)

    def test_transfer(self):
        _, histories, _ = campaign(1490001)
        for history, target in zip(histories[:2], [[0, -6], [5, 9]], strict=True):
            raw, _, filtered, wide, _, _ = history
            _, req, run = filtered
            self.assertEqual(run['result']['draws'], [target])
            self.assertEqual(run['trace'], wide[2]['trace'])
            wrong = deepcopy(run)
            next(e for e in wrong['trace'] if e['phase'] == 'shrink' and
                 e['verdict'] == 'reject')['verdict'] = 'fail'
            with self.assertRaises(ValueError):
                validate(raw[2], wrong, req['program'], req['budget'])

    def test_recheck(self):
        old = report('signed-pair-intermediate')['batches']
        for previous, new in zip(old, report('signed-pair-sweep-1490187')['batches'], strict=True):
            self.assertEqual(previous['inputs'], new['inputs'])
        finding, = old[1]['findings']
        self.assertEqual((finding['occurrences'], finding['difference']['category']),
                         (2, 'shrink:.choice_nodes'))
        self.assertEqual(finding['reduced'], dict(seed=5868043997076835003, budget=8,
            program=dict(kind='list', minimum=2, maximum=2, lo=-15, hi=15, multiple_of=3,
                         fail_at=1, fail_through=6, suppress_filter=True)))
        check = report('signed-pair-recheck')
        self.assertEqual(set(check['workers']), MATCHED)
        sources = {}
        start = 0
        for name, size in [('sweep-1490187', 48), ('sweep-1490397', 48), ('intermediate', 49)]:
            file = 'signed-pair-'+name+'.json'
            sources[file] = dict(start=start, count=size,
                                 sha256=hashlib.sha256((DIRECTORY/file).read_bytes()).hexdigest())
            start += size
        self.assertEqual(check['sources'], sources)
        for scores in check['workers'].values():
            self.assertEqual(scores, {k: dict(matched=v['count'], errors=0, differences=0)
                                      for k,v in sources.items()})

    def test_parent_streams(self):
        for seed in (1490187,1490397):
            data = report(f'signed-pair-sweep-{seed}')
            self.assertEqual(data['seed'], seed)
            self.assertEqual({b['family'] for b in data['batches']}, set(SIGNED_PAIRS))
            for batch in data['batches']:
                family = SIGNED_PAIRS[batch['family']]
                salt = (seed + SALT_ORDER.index(family)*0x9e3779b97f4a7c15) % 2**64
                inputs = []
                def wrap(tc):
                    case = draw(tc, family, salt, vary_budget=True)
                    case['program'].update(kind='list', minimum=2, maximum=2)
                    inputs.append(case)
                h.run(wrap, seed=salt, test_cases=24, phases=[h.Phase.generate],
                      database=None, print_blob=False, suppress_health_check=[h.HealthCheck.too_slow])
                actual = []
                h.run(lambda tc: actual.append(draw(tc, batch['family'], salt, vary_budget=True)),
                      seed=salt, test_cases=24, phases=[h.Phase.generate],
                      database=None, print_blob=False, suppress_health_check=[h.HealthCheck.too_slow])
                self.assertEqual(actual, inputs)
                self.assertEqual((batch['inputs'],batch['failures'],batch['findings']), (inputs,0,[]))
                self.assertGreater(len({x['budget'] for x in inputs}), 1)
