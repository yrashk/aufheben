import copy
import json
from pathlib import Path
import struct
import unittest

from affine_history import measure
from conformance import compare
import float_stream as law
from reference import h, g

STEPS = 'single adjacent longer fresh replay tighten last_half fallback wide'.split()


class Stream(unittest.TestCase):
    def test_reports(self):
        good = set('python python-frontend cpp cpp-adapted go java typescript racket'.split())
        errors = {'c','cobol','kotlin','ada','pascal','fortran'}
        seen = set()
        for suffix, seed in [('',1585101), ('-fresh',1585259)]:
            rows, cases, digest = law.campaign(seed)
            seen.update(json.dumps(row, sort_keys=True) for row in rows)
            report = json.loads(Path(f'reports/float-stream{suffix}.json').read_text())
            self.assertEqual((rows, digest, seed), (report['examples'], report['sha256'], report['seed']))
            self.assertEqual(set(report['workers']), good | errors | {'lua'})
            for worker, groups in report['workers'].items():
                self.assertEqual(list(groups), STEPS)
                for step, group in groups.items():
                    category = {'replay':'replay:error','tighten':'control:replay:error'}.get(step,'worker')
                    if worker in good or (worker == 'lua' and step in ('replay','tighten')):
                        category = 'exact'
                    self.assertEqual(group['counts'], {category:12}, (worker,step))
            self.assertEqual(measure('python -S ../implementations/python/worker.py', cases),
                             report['workers']['python'])
        self.assertEqual(len(seen), 23)

    def test_collision_and_suffix(self):
        steps = {k:(req,exp) for k,req,exp in law.probes(0,30,100,0,3)}
        req, expected = steps['replay']
        self.assertEqual(req['blob'], 'AAMAAAACSSINBQAA8D8ACgEAAABDAQE=')
        self.assertEqual(expected['trace'][0]['draws'][0][1:], [67,True])
        for limit, error in [(67,ValueError),(68,h.DidNotReproduce)]:
            def body(tc):
                x, n, bit = tc.draw(law.generator(req['program']))
                if x == 1 and n >= limit and bit:
                    raise ValueError('matched')
            with self.assertRaises(error):
                h.run(body, seed=0, database=None, test_cases=1, reproduce_blob=req['blob'])
        for index, value in [(0,1.0),(1,79)]:
            original = steps['adjacent'][1]
            changed = copy.deepcopy(original)
            changed['trace'][0]['choice_nodes'][index]['value'] = value
            self.assertEqual(compare(original,changed)['field'], f'.choice_nodes[{index}].value')

    def test_rejection_schedule(self):
        for budget, expected in [(1,[0x050d2249,0x1bd2e83e]),
                                 (2,[0,0x050d2249,0x1bd2e83e,0x0266072b,0x1cf265eb])]:
            words, passed = [], []
            def observe(o):
                if isinstance(o, h.TestCaseObservation):
                    raw = o.metadata.choice_nodes[0]['value']
                    words.append(struct.unpack('>Q',struct.pack('>d',raw))[0] - (1023 << 52))
            def body(tc):
                pair = tc.draw(g.tuples(g.floats(width=32,min_value=1.,max_value=1.+2**-23),g.booleans()))
                tc.assume(pair[0] > 1)
                passed.append(pair)
            with h.observe(observe):
                h.run(body, seed=0, database=None, test_cases=budget, phases=[h.Phase.generate],
                      observability_phases=[h.Phase.generate])
            self.assertEqual(words, expected)
            self.assertEqual(passed, [(1+2**-23,False)]*budget)
