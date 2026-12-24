import copy
import json
from pathlib import Path
import struct
import unittest

from affine_history import measure
from check_endpoints import check_history
from mixed_campaign import generator
from recheck import replay_difference
import zero_projection as law

STEPS = 'both neither floor ceiling returned crossed tight_floor tight_ceiling widen'.split()


class ZeroProjection(unittest.TestCase):
    def test_reports(self):
        paths = set('python python-frontend cpp cpp-adapted go java typescript racket'.split())
        errors = set('ada pascal fortran c lua cobol kotlin'.split())
        examples = set()
        for suffix, seed in [('',1582101),('-fresh',1582259)]:
            rows,cases,digest = law.campaign(seed)
            examples.update(json.dumps(row,sort_keys=True) for row in rows)
            report = json.loads(Path(f'reports/zero-projection{suffix}.json').read_text())
            report = check_history(self, 'zero-projection', suffix, report, STEPS)
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            self.assertEqual(set(report['workers']),paths | errors)
            for field in ('tail','reverse'):
                self.assertEqual({row[field] for row in rows},{True,False})
            before = json.loads(Path(f'reports/racket-zero-before/zero-projection{suffix}.json').read_text())
            self.assertEqual(before['sha256'],digest)
            expected = dict(before['workers'],racket={s:{'counts':{'exact':12}} for s in STEPS})
            self.assertEqual(report['workers'],expected)
            for worker,groups in before['workers'].items():
                self.assertEqual(list(groups),STEPS)
                for name,group in groups.items():
                    category = 'exact'
                    if worker in errors:
                        category = 'control:replay:error' if name.startswith('tight') else 'replay:error'
                    elif not worker.startswith('python') and (name in ('both','ceiling')
                            or (worker != 'racket' and name=='floor')):
                        category = 'replay:event'
                        diff = group['first']['difference']
                        self.assertIn('.draws',diff['field'])
                        self.assertEqual((diff['rust'],diff['candidate']),
                                         ('8000000000000000','0000000000000000'))
                    self.assertEqual(group['counts'],{category:12},(worker,name))
            self.assertEqual(measure('python -S ../implementations/python/worker.py',cases),
                             report['workers']['python'])
        self.assertEqual(len(examples),23)

    def test_changed_predicate(self):
        for row in law.examples(1582101):
            _,req,_ = next(law.probes(**row))
            gen = generator(req['program'])
            for sign,error,count in [(True,ValueError,1),(False,law.ref.h.DidNotReproduce,4)]:
                seen = []
                def body(tc):
                    a,b,tail = tc.draw(gen)
                    signs = [struct.pack('>d',x).hex() for x in (a,b)]
                    seen.append((signs,tail))
                    if all((word[0]=='8')==sign for word in signs):
                        raise ValueError('matched sign')
                with self.assertRaises(error):
                    law.ref.h.run(body,seed=0,test_cases=1,database=None,reproduce_blob=req['blob'])
                self.assertEqual(seen,[(['8000000000000000']*2,row['tail'])]*count)

    def test_distinguish_raw_and_projection(self):
        steps = {name:(req,result) for name,req,result in law.probes(128,128,False,True)}
        req,expected = steps['both']
        self.assertEqual(req['blob'],'AAMAAAACAAAAAAAA8EcC/////////8cBAQ==')
        event = expected['trace'][0]
        self.assertEqual(event['draws'],steps['returned'][1]['trace'][0]['draws'])
        for key in ('floor','ceiling','neither','widen'):
            self.assertEqual(steps[key][0]['blob'],req['blob'])
        for field in ('draws','choice_nodes'):
            mutated = copy.deepcopy(event)
            mutated[field] = steps['floor' if field=='draws' else 'returned'][1]['trace'][0][field]
            diff = replay_difference(expected,dict(event=mutated,blob=expected['result']['blob']),exact_blob=True)
            self.assertIn(field,diff['field'])
