import copy
import json
from pathlib import Path
import struct
import unittest

from affine_history import measure
from conformance import compare
from check_lua_sampling import BATCHES, FAMILIES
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
            before = json.loads(Path(f'reports/float-stream-before{suffix}.json').read_text())
            for field in ('examples','sha256','seed','hegeltest','libhegel'):
                self.assertEqual(report[field],before[field])
            self.assertEqual(report['workers'], dict(before['workers'],
                             lua={s:{'counts':{'exact':12}} for s in STEPS}))
            self.assertEqual(set(report['workers']), good | errors | {'lua'})
            for worker, groups in before['workers'].items():
                self.assertEqual(list(groups), STEPS)
                for step, group in groups.items():
                    category = {'replay':'replay:error','tighten':'control:replay:error'}.get(step,'worker')
                    if worker in good or (worker == 'lua' and step in ('replay','tighten')):
                        category = 'exact'
                    self.assertEqual(group['counts'], {category:12}, (worker,step))
            self.assertEqual(measure('python -S ../implementations/python/worker.py', cases),
                             report['workers']['python'])
        self.assertEqual(len(seen), 23)

    def test_sampling(self):
        before = json.loads(Path('reports/lua-float-generation.json').read_text())
        seen = set()
        for suffix, seed, count in BATCHES:
            report = json.loads(Path(f'reports/lua-sampling{suffix}.json').read_text())
            self.assertEqual((report['seed'], report['cases'], report['control']), (seed, count, False))
            self.assertEqual([b['family'] for b in report['batches']], FAMILIES)
            for b in report['batches']:
                self.assertEqual((b['failures'],b['findings'],b['cases'],len(b['inputs'])),(0,[],count,count))
                seen.update(json.dumps(r,sort_keys=True) for r in b['inputs'])
            if not suffix:
                for old, new in zip(before['batches'],report['batches'][:4],strict=True):
                    self.assertEqual(old['family'],new['family'])
                    self.assertEqual(old['inputs'],new['inputs'])
        self.assertEqual(len(seen), 1116)

    def test_collision_and_suffix(self):
        steps = {k:(req,exp) for k,req,exp in law.probes(0,30,100,0,3)}
        single = steps['single'][0]
        literal = copy.deepcopy(single['program'])
        literal['parts'][0] = dict(kind='constant', value=1)
        run = law.ref.record(literal, 0, budget=1, generator=law.generator(literal))
        self.assertEqual(run['trace'][0]['draws'], [(1,79,False)])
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
