from copy import deepcopy
import unittest

from affine_filter import schedule, validate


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
