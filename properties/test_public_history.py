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

    def test_pool_and_target(self):
        import json
        for campaign,subsets,total,method in [(law.pool,3,21,'new_pool'),(law.search,6,42,'target')]:
            distinct = set()
            for seed,suffix in [(1531101,''),(1531259,'-fresh')]:
                actual = law.run(campaign,seed)
                self.assertEqual(actual,report('public-'+campaign.__name__+suffix))
                self.assertEqual(len(actual['subsets']),subsets)
                for row in actual['examples']:
                    distinct.update(json.dumps(p,sort_keys=True) for _,p,_ in campaign(**row))
                for r in actual['subsets'].values():
                    self.assertEqual((r['total'],r['exact'],r['errors']),(4,0,4))
                    failure, = r['first']['native']['failures']
                    self.assertEqual(failure[0],'AttributeError')
                    self.assertIn(method,failure[1][0])
            self.assertEqual(len(distinct),total)

    def test_reusable_is_not_consumed(self):
        history = list(law.pool(2,0,1))
        _,p,_ = history[1]
        history[1] = ('after',dict(p,mode='reuse'),None)
        actual, = law.execute([history],'-I')
        self.assertEqual(actual[1]['calls'][0]['sizes'],[2,2,0,0])
        with self.assertRaisesRegex(ValueError,'candidate'):
            law.verify_pool(history,actual)

    def test_rejected_winner(self):
        history = list(law.search(2,0,1))
        actual, = law.execute([history],'-I')
        self.assertEqual(actual[2]['calls'][10:],[64,129978,129979,129981])
        self.assertEqual(actual[3]['calls'][10:],[220065,220066,220064,3937])
        # Promote the rejected score while keeping the rest of the event consistent.
        stale = actual[2]
        stale['calls'][11] = 220065
        event = stale['events'][11]
        event[1] = 'gave_up'
        event[2]['x_1'] = event[3][0]['value'] = 220065
        event[4]['target:reading'] = 220065.0
        with self.assertRaisesRegex(ValueError,'budget'):
            law.verify_search(history,actual)
