from copy import deepcopy
import hashlib
import json
import unittest

import dependent_history
import dependent_public
from test_wide_replay import DIRECTORY, report
from recheck import cases


class DependentHistory(unittest.TestCase):
    def test_campaigns(self):
        distinct = set()
        paths = {'c', 'java', 'python', 'python-frontend', 'lua'}
        steps = {'before_copy', 'copy', 'filtered', 'original', 'reverse', 'repair', 'collapsed'}
        for suffix, seed in [('', 1479001), ('-fresh', 1479137)]:
            examples, histories, digest = dependent_history.campaign(seed)
            self.assertEqual({r['divisor'] for r in examples}, {2, 3})
            self.assertTrue(any(abs(r['program']['lo']) >= 2**53 for r in examples))
            for history in histories:
                distinct.update(json.dumps(req, sort_keys=True) for _, req, _ in history)
            for tag in ([suffix] if suffix else ['-before', '']):
                data = report('dependent-history'+tag)
                self.assertEqual((data['seed'], data['examples'], data['sha256']), (seed, examples, digest))
                self.assertEqual(set(data['workers']), paths)
                for worker, groups in data['workers'].items():
                    self.assertEqual(set(groups), steps)
                    for step, group in groups.items():
                        category = 'exact'
                        if tag == '-before':
                            if step not in ('before_copy', 'copy', 'filtered') and worker != 'lua':
                                category = 'replay:error'
                            elif worker == 'c' or (worker == 'java' and step == 'filtered'):
                                category = 'worker'
                            elif worker == 'python' and step == 'filtered':
                                category = 'generate:.verdict'
                        self.assertEqual(group['counts'], {category: 10})
                        self.assertEqual('first' in group, category != 'exact')
        self.assertEqual(len(distinct), 133)

    def test_predicate_and_copy_faults(self):
        _, histories, _ = dependent_history.campaign(1479001)
        for history in histories:
            _, req, run = history[2]
            mutant = deepcopy(run)
            for event in mutant['trace']:
                event['verdict'] = 'reject' if event['draws'][0] % req['program']['multiple_of'] else 'pass'
            with self.assertRaisesRegex(ValueError, 'predicate'):
                dependent_history.validate(req['program'], mutant, req['budget'])
            _, req, run = history[1]
            mutant = deepcopy(run)
            mutant['trace'][10]['choice_nodes'][2]['constraints'] = run['trace'][9]['choice_nodes'][2]['constraints']
            with self.assertRaisesRegex(ValueError, 'dynamic constraints'):
                dependent_history.validate(req['program'], mutant, req['budget'])

    def test_public_api(self):
        distinct = set()
        for suffix, seed in [('', 1479001), ('-fresh', 1479137)]:
            data = dependent_public.run(seed)
            self.assertEqual(data, report('dependent-public'+suffix))
            self.assertEqual(len(data['subsets']), 8)
            for result in data['subsets'].values():
                self.assertEqual(result, dict(exact=10, total=10))
            distinct.update(json.dumps(req, sort_keys=True) for _, req, _ in dependent_public.requests(seed))
        self.assertEqual(len(distinct), 152)

    def test_history_sources(self):
        data = report('dependent-history-recheck')
        self.assertEqual(set(data['workers']), {'c', 'java', 'lua', 'python', 'python-frontend'})
        errors = {'dependent-meetings.json': 58, 'dependent-schedule.json': 7,
                  'whole-word-intervals.json': 90, 'c-dependent-1479251.json': 44}
        self.assertEqual(set(data['sources']), set(errors))
        distinct = set()
        for name, source in data['sources'].items():
            inputs = [dict(r, budget=r.get('budget', dependent_history.ref.OPTIONS['test_cases']))
                      for _, r in cases(json.loads((DIRECTORY/name).read_text()), None)]
            self.assertEqual(len(inputs), source['count'])
            distinct.update(json.dumps(r, sort_keys=True) for r in inputs)
            outside = sum(r['program']['hi'] >= 2**63 or r['program']['lo'] < -2**63 for r in inputs)
            self.assertEqual(outside, errors[name])
            self.assertEqual(source['sha256'], hashlib.sha256((DIRECTORY/name).read_bytes()).hexdigest())
            for worker, results in data['workers'].items():
                row = results[name]
                missing = errors[name] if worker in ('c', 'lua') else 0
                self.assertEqual((row['errors'], row['differences'], row['matched']),
                                 (missing, 0, source['count']-missing))
        self.assertEqual(len(distinct), 471)

    def test_copy_control(self):
        control = report('dependent-history-control')
        baseline = report('dependent-history')
        self.assertEqual(control['sha256'], baseline['sha256'])
        groups = control['workers']['c-no-copy']
        self.assertEqual(groups.keys(), baseline['workers']['c'].keys())
        for step, group in groups.items():
            category = 'generate:.choice_nodes' if step in ('copy', 'filtered') else 'exact'
            self.assertEqual(group['counts'], {category: 10})
        first = groups['copy']['first']['difference']
        self.assertEqual((first['call'], first['rust_draws'], first['candidate_draws']),
                         (10, [1, 1, 1], [2, 1, 2]))
