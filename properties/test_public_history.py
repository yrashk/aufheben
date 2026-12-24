"""Check public streams against an independent model before scoring the native frontend."""
import unittest

import public_history as law
from test_wide_replay import report


class Histories(unittest.TestCase):
    def test_streams(self):
        for campaign in (law.database,law.origins):
            distinct = set()
            for seed,suffix in [(1530101,''),(1530259,'-fresh')]:
                actual = law.run(campaign,seed)
                self.assertEqual(actual,report('public-'+campaign.__name__+suffix))
                distinct.update(tuple(sorted(row.items())) for row in actual['examples'])
                for name,r in actual['subsets'].items():
                    passed = (name in ('store','primary','recorded','repaired') or
                              name.endswith(('-generate','-collapse')))
                    self.assertEqual(r['total'],4)
                    self.assertEqual(r['exact'],4 if passed else 0)
                    if name in ('empty','isolate'):
                        self.assertEqual(r['unreached'],4)
                    elif not passed:
                        self.assertIn('first',r)
            self.assertEqual(len(distinct),7)

    def test_lost_secondary(self):
        steps = list(law.database(2,0,1))
        # Switch to the key which only ever held the primary.
        steps.insert(9,('missing',dict(steps[4][1],key='C'),None))
        result, = law.execute([steps],'-I')
        self.assertEqual(result[4]['calls'],[1,2,2])
        self.assertEqual(result[9]['calls'],[1])
        self.assertEqual(result[9]['failures'],[])

    def test_reporting_order(self):
        steps = list(law.origins(2))
        outputs, = law.execute([steps],'-I')
        runs = {name:r for (name,_,_),r in zip(steps,outputs,strict=True)}
        one = runs['positive-upper-single']
        both = runs['positive-upper-multiple']
        self.assertEqual(one['calls'],both['calls'])
        self.assertNotEqual(one['events'],both['events'])
        negative = runs['negative-lower-multiple']
        self.assertEqual(negative['calls'][-2:],[-1,-2])
        self.assertEqual([e[2]['x_1'] for e in negative['events'][-2:]],[-2,-1])
        self.assertEqual(len(runs['negative-lower-collapse']['failures']),1)
