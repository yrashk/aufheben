from copy import deepcopy
import hashlib
import json
import unittest

import list_shrink_public
from pair_filter_history import campaign, ref, validate
from recheck import cases, restore_seed
from test_wide_replay import DIRECTORY, report


class PairFilter(unittest.TestCase):
    def test_reports(self):
        seen = set()
        steps = {'raw', 'short', 'filtered', 'replay', 'repair'}
        cohort = {'lua', 'java', 'racket', 'kotlin', 'python', 'python-frontend', 'c'}
        for seed, suffix in [(1487001, ''), (1487129, '-fresh')]:
            rows, histories, digest = campaign(seed)
            self.assertEqual(len(rows), 10)
            for history in histories:
                seen.update(json.dumps(req, sort_keys=True) for _, req, _ in history)
            for tag in ([suffix] if suffix else ['', '-before', '-control']):
                data = report('pair-filter-history'+tag)
                self.assertEqual((data['seed'], data['examples'], data['sha256']), (seed, rows, digest))
                self.assertEqual(set(data['workers']), {'c-no-transfer'} if tag == '-control' else cohort)
                for worker, groups in data['workers'].items():
                    self.assertEqual(set(groups), steps)
                    for step, group in groups.items():
                        expected = {'exact': 10}
                        if worker == 'c' and tag == '-before' and step not in ('replay', 'repair'):
                            expected = {'worker': 10}
                        if tag == '-control' and step in ('raw', 'filtered'):
                            expected = {'exact': 1, 'shrink:.accepted': 9}
                            self.assertEqual(group['first']['difference']['call'], 29)
                        self.assertEqual(group['counts'], expected)
            public = list_shrink_public.run('pair', seed)
            self.assertEqual(public, report('list-pair-public'+suffix))
            self.assertEqual(public['subsets'], {s: dict(exact=10, total=10) for s in steps})
        self.assertEqual(len(seen), 93)

    def test_rejections_and_minimum(self):
        _, histories, _ = campaign(1487001)
        raw, _, filtered, _, _ = histories[0]
        _, req, run = filtered
        self.assertEqual(req['budget'], 5)
        self.assertEqual(run['result']['draws'], [[7, 9]])
        self.assertEqual(run['result']['blob'], 'AAIAAAAACgEAAAAHAAoBAAAACQ==')
        wrong = deepcopy(raw[2])
        wrong['trace'][1]['verdict'] = 'reject'
        with self.assertRaisesRegex(ValueError, 'unfiltered verdict'):
            validate(wrong, run, req['program'], 5)
        for phase in ('generate', 'shrink'):
            changed = deepcopy(run)
            next(e for e in changed['trace'] if e['phase'] == phase and
                 e['verdict'] == 'reject')['verdict'] = 'pass'
            with self.assertRaises(ValueError):
                validate(raw[2], changed, req['program'], 5)
        changed = deepcopy(run)
        changed['result']['blob'] = 'AAIAAAAACgEAAAAJAAoBAAAABw=='
        with self.assertRaises(ValueError):
            validate(raw[2], changed, req['program'], 5)

    def test_prior_inputs(self):
        for tag in ('', '-fresh', '-before'):
            main = report('pair-windows'+('' if tag == '-before' else tag))
            rerun = report('c-pair-windows'+tag)
            self.assertEqual(main['sha256'], rerun['sha256'])
            scores = rerun['workers']['c']
            self.assertEqual(set(scores), {'wide','short','narrow','reopen','raise'})
            for step, group in scores.items():
                error = tag == '-before' and step in ('wide','short','narrow')
                self.assertEqual(group['counts'], {'worker' if error else 'exact': 13})
        before, after = report('c-pair-recheck-before'), report('c-pair-recheck')
        self.assertEqual(before['sources'], after['sources'])
        seen = set()
        for name, source in after['sources'].items():
            data = (DIRECTORY/name).read_bytes()
            self.assertEqual(hashlib.sha256(data).hexdigest(), source['sha256'])
            for _, case in cases(json.loads(data), None):
                item = dict(restore_seed(case), budget=case.get('budget', ref.OPTIONS['test_cases']))
                seen.add(json.dumps(item, sort_keys=True))
            self.assertEqual(before['workers']['c'][name]['errors'], source['count'])
            self.assertEqual(after['workers']['c'][name],
                             dict(matched=source['count'], differences=0, errors=0))
        self.assertEqual(sum(s['count'] for s in after['sources'].values()), 995)
        self.assertEqual(len(seen), 844)

    def test_varied_budgets(self):
        for seed in (1487187, 1487397):
            data = report(f'c-fixed-pair-{seed}')
            self.assertEqual(data['seed'], seed)
            self.assertEqual({b['family'] for b in data['batches']},
                             {'fixed-pair-'+x for x in ('window', 'sum', 'bytes', 'wide')})
            for batch in data['batches']:
                self.assertEqual((len(batch['inputs']), batch['failures'], batch['findings']), (32, 0, []))
                self.assertGreater(len({r['budget'] for r in batch['inputs']}), 1)
