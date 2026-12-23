import hashlib
import json
from pathlib import Path
from copy import deepcopy
import unittest

from affine_filter import examples, schedule, validate


class AffineFilter(unittest.TestCase):
    def test_constant_collision(self):
        runs = list(schedule('constant', 7, 1, 0, 2, 2))
        self.assertEqual([len(run['trace']) for _, _, run in runs], [2, 2, 50, 2, 2, 459])
        self.assertEqual([run['result']['status'] for _, _, run in runs],
                         ['pass', 'pass', 'health_check', 'pass', 'pass', 'unsatisfiable'])

    def test_mutations(self):
        _, request, run = list(schedule('noncoprime', 12, 100, -4, 6, 11))[1]
        first = run['trace'][0]
        self.assertEqual(first['draws'], [6])
        self.assertEqual(first['choice_nodes'][0]['value'], 0)
        for mutant in ('choice', 'callback', 'raw-filter'):
            bad = deepcopy(run)
            if mutant == 'choice':
                bad['trace'][0]['choice_nodes'][0]['value'] = 6
            elif mutant == 'callback':
                bad['trace'][0]['draws'] = [0]
            else:
                event = next(e for e in bad['trace'] if e['choice_nodes'][0]['value'] % 6
                             and e['verdict'] == 'pass')
                event['verdict'] = 'reject'
            with self.assertRaises(ValueError):
                validate(request['program'], request['budget'], bad)

    def test_evidence(self):
        reports = Path(__file__).parent / 'reports'
        paths = set(json.loads((reports / 'filter-budget.json').read_text())['workers'])
        distinct = set()
        for seed, suffix in ((935507, ''), (935511, '-fresh')):
            cases = examples(seed)
            inputs = [dict(family=name, **request) for name, request, _ in cases]
            digest = hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()
            distinct.update(json.dumps(x, sort_keys=True) for x in inputs)
            stages = ['-expanded' + suffix, suffix]
            if not suffix:
                stages.append('-before')
            for stage in stages:
                data = json.loads((reports / f'affine-filter{stage}.json').read_text())
                self.assertEqual((data['seed'], data['inputs'], data['sha256']), (seed, inputs, digest))
                measured = set(data['workers'])
                if stage == '-before':
                    self.assertEqual(len(measured), 7)
                    gaps = {'c', 'dart'}
                else:
                    self.assertEqual(measured, paths)
                    gaps = {'ada', 'pascal', 'lira', 'fortran', 'cobol'} if 'expanded' in stage else set()
                for key, groups in data['workers'].items():
                    self.assertEqual(set(groups), {'generated', 'constant', 'one-case', 'noncoprime'})
                    for family, row in groups.items():
                        n = 36 if family == 'generated' else 6
                        if key not in gaps:
                            self.assertEqual(row, dict(errors=0, differences=0, matched=n))
                        elif key in ('ada', 'pascal'):
                            if family == 'constant':
                                diff = row['difference']
                                self.assertEqual((diff['index'], diff['call'], diff['rust'], diff['candidate']),
                                                 (2, 0, 'reject', 'pass'))
                        else:
                            self.assertEqual(row['errors'], n)
        self.assertEqual(len(distinct), 90)
