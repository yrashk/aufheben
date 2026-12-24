import copy
import json
from pathlib import Path
import unittest

from affine_history import measure
import float_slots as law
from mixed_campaign import generator
from recheck import replay_difference

STEPS = 'equal adjacent wide as_integer as_float forced reread'.split()


class Slots(unittest.TestCase):
    def test_reports(self):
        good = set('python python-frontend cpp cpp-adapted go java typescript racket'.split())
        force = set('kotlin c cobol lua'.split())
        seen = set()
        for suffix, seed in [('', 1584101), ('-fresh', 1584259)]:
            report = json.loads(Path(f'reports/float-slots{suffix}.json').read_text())
            rows, cases, digest = law.campaign(seed)
            self.assertEqual((seed, rows, digest), (report['seed'], report['examples'], report['sha256']))
            seen.update(json.dumps(row, sort_keys=True) for row in rows)
            for field in ('reverse', 'forced', 'tail', 'compressed'):
                self.assertEqual({row[field] for row in rows}, {False, True})
            self.assertEqual(set(report['workers']), good | force | {'ada','pascal','fortran'})
            for worker, groups in report['workers'].items():
                self.assertEqual(list(groups), STEPS)
                for step, group in groups.items():
                    category = 'control:replay:error' if step.startswith('as_') else 'replay:error'
                    if worker in good or step == 'reread' or (step == 'forced' and worker in force):
                        category = 'exact'
                    self.assertEqual(group['counts'], {category: 12}, (worker, step))
            self.assertEqual(measure('python -S ../implementations/python/worker.py', cases),
                             report['workers']['python'])
        self.assertEqual(len(seen), 23)

    def test_precision_and_forcing(self):
        steps = {k:(req, exp) for k,req,exp in law.probes(1,False,True,True,False)}
        req, exp = steps['adjacent']
        self.assertEqual(req['blob'], 'AAMAAAACAQAAAAAA8D8ACgEAAAABAQE=')
        self.assertEqual(exp['trace'][0]['draws'], steps['equal'][1]['trace'][0]['draws'])
        for step, field, value in [('adjacent','value',1.0), ('forced','was_forced',False)]:
            expected = steps[step][1]
            event = copy.deepcopy(expected['trace'][0])
            event['choice_nodes'][0][field] = value
            diff = replay_difference(expected, dict(event=event,blob=expected['result']['blob']),exact_blob=True)
            self.assertEqual(diff['category'], 'replay:event')
        self.assertEqual(steps['forced'][1]['result']['blob'], steps['reread'][0]['blob'])
        for step, error in [('wide', ValueError), ('adjacent', law.ref.h.DidNotReproduce)]:
            req = steps[step][0]
            def body(tc):
                x, n, tail = tc.draw(generator(req['program']))
                if x > n and tail:
                    raise ValueError('distinct')
            with self.assertRaises(error):
                law.ref.h.run(body, seed=0, database=None, test_cases=1, reproduce_blob=req['blob'])
