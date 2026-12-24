from copy import deepcopy
import hashlib
import json
import unittest

import list_shrink_public
import singleton_history
import singleton_stalled
from differential import SALT_ORDER, SINGLETONS, draw, h, oracle
from test_wide_replay import DIRECTORY, report


COHORT = {'c','java','kotlin','lua','python','python-frontend','racket'}


class SingletonHistory(unittest.TestCase):
    def test_histories(self):
        combined = set()
        for name, module, sizes, unique in [('singleton', singleton_history, (10,10), 90),
                                             ('stalled', singleton_stalled, (3,4), 42)]:
            slug = module.__name__.replace('_','-')
            steps = {'scalar','single','unbox','box','repair'}
            if name == 'stalled':
                steps.add('nearer')
            seen = set()
            for seed, suffix, count in [(1489001,'',sizes[0]), (1489127,'-fresh',sizes[1])]:
                rows, histories, digest = module.campaign(seed)
                self.assertEqual(len(rows), count)
                self.assertEqual({x['cut'] < 0 for x in rows}, {False, True})
                for history in histories:
                    seen.update(json.dumps(req,sort_keys=True) for _,req,_ in history)
                for tag in ([suffix] if suffix else ['', '-before', '-control']):
                    data = report(slug+tag)
                    self.assertEqual((data['examples'], data['seed'], data['sha256']), (rows,seed,digest))
                    workers = data['workers']
                    self.assertEqual(set(workers), {'extra-markers'} if tag == '-control' else COHORT)
                    for worker, groups in workers.items():
                        self.assertEqual(set(groups), steps)
                        for step, group in groups.items():
                            category = 'exact'
                            if step == 'single' and tag in ('-before','-control'):
                                if worker in ('c','java','kotlin'):
                                    category = 'worker'
                                elif worker in ('python','extra-markers'):
                                    category = 'shrink:.choice_nodes'
                                elif worker == 'racket':
                                    category = 'length'
                            self.assertEqual(group['counts'], {category:count})
                public = list_shrink_public.run(name, seed)
                self.assertEqual(public, report('list-'+name+'-public'+suffix))
                self.assertEqual(public['subsets'], {s:dict(exact=count,total=count) for s in steps})
            self.assertEqual(len(seen), unique)
            combined.update(seen)
        self.assertEqual(len(combined), 132)

    def test_choice_mutations(self):
        history = list(singleton_history.probes(-100,100,-9,2,0,12))
        _, req, run = history[1]
        self.assertEqual(run['result']['blob'], 'AAEAAAAACgEAAAD2')
        self.assertEqual(run['trace'][12]['draws'], [[0]])
        for field in ('choice_nodes','accepted','draws'):
            changed = deepcopy(run)
            event = changed['trace'][12]
            event[field] = {'choice_nodes': [], 'accepted': True, 'draws': [0]}[field]
            with self.assertRaises(ValueError):
                oracle.validate_singleton(req['program'], 0, 12, changed)
        _, cases, _ = singleton_stalled.campaign(1489001)
        self.assertEqual(cases[0][1][2]['result']['draws'], [[483]])
        self.assertEqual(cases[0][-1][2]['trace'][0]['draws'], [[129]])

    def test_parent_streams(self):
        for seed in (1489187,1489397):
            data = report(f'singleton-sweep-{seed}')
            self.assertEqual(data['seed'], seed)
            self.assertEqual({b['family'] for b in data['batches']}, set(SINGLETONS))
            for batch in data['batches']:
                family = SINGLETONS[batch['family']]
                salt = (seed + SALT_ORDER.index(family)*0x9e3779b97f4a7c15) % 2**64
                inputs = []
                def wrap(tc):
                    case = draw(tc, family, salt, vary_budget=True)
                    case['program'].update(kind='list', minimum=1, maximum=1)
                    inputs.append(case)
                h.run(wrap, seed=salt, test_cases=16, phases=[h.Phase.generate],
                      database=None, print_blob=False, suppress_health_check=[h.HealthCheck.too_slow])
                actual = []
                h.run(lambda tc: actual.append(draw(tc, batch['family'], salt, vary_budget=True)),
                      seed=salt, test_cases=16, phases=[h.Phase.generate],
                      database=None, print_blob=False, suppress_health_check=[h.HealthCheck.too_slow])
                self.assertEqual(actual, inputs)
                self.assertEqual((batch['inputs'],batch['failures'],batch['findings']), (inputs,0,[]))
                self.assertGreater(len({x['budget'] for x in inputs}), 1)

    def test_reductions(self):
        prior, = report('singleton-crossing-before')['batches']
        self.assertEqual(prior['inputs'], report('singleton-sweep-1489187')['batches'][0]['inputs'])
        finding, = prior['findings']
        self.assertEqual((finding['difference']['category'],finding['occurrences']), ('shrink:.choice_nodes',10))
        self.assertEqual(finding['reduced'], dict(program=dict(kind='list', minimum=1, maximum=1,
                         lo=-2, hi=0, fail_at=-1, fail_through=-1), seed=3176700307627326072, budget=8))
        for slug, total in [('singleton-recheck',17),('singleton-sweep',128)]:
            data = report(slug)
            self.assertEqual(set(data['workers']), COHORT)
            self.assertEqual(sum(r['count'] for r in data['sources'].values()), total)
            for name, source in data['sources'].items():
                self.assertEqual(hashlib.sha256((DIRECTORY/name).read_bytes()).hexdigest(), source['sha256'])
                for groups in data['workers'].values():
                    self.assertEqual(groups[name], dict(matched=source['count'], errors=0, differences=0))
