import copy
import json
from pathlib import Path
import struct
import unittest

from affine_history import measure
import float_plateau as law
from recheck import replay_difference

STEPS = 'half product below shift_below tie shift_tie above shift_above finite'.split()


class Plateau(unittest.TestCase):
    def test_reports(self):
        good = {'python','python-frontend','racket'}
        affected = {'cpp','cpp-adapted','java','go','typescript'}
        errors = {'ada','c','cobol','fortran','kotlin','lua','pascal'}
        examples = set()
        for suffix,seed in [('',1583101),('-fresh',1583259)]:
            rows,cases,digest = law.campaign(seed)
            examples.update(json.dumps(row,sort_keys=True) for row in rows)
            report = json.loads(Path(f'reports/float-plateau{suffix}.json').read_text())
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            self.assertEqual(set(report['workers']),good|affected|errors)
            for field in ('reverse','tail'):
                self.assertEqual({row[field] for row in rows},{True,False})
            for worker,groups in report['workers'].items():
                self.assertEqual(list(groups),STEPS)
                for name,g in groups.items():
                    category = 'exact'
                    if worker in errors:
                        category = 'control:replay:error' if name=='finite' else 'replay:error'
                    elif worker in affected and name in ('half','below','tie'):
                        category = 'replay:event'
                        self.assertIn('.draws',g['first']['difference']['field'])
                    self.assertEqual(g['counts'],{category:12},(worker,name))
            self.assertEqual(measure('python -S ../implementations/python/worker.py',cases),
                             report['workers']['python'])
        self.assertEqual(len(examples),23)

    def test_predicate_and_projection_mutations(self):
        steps = {name:(req,expected) for name,req,expected in law.probes(128,0,1,False,True)}
        for name,blob,projected,mutant in [
                ('half','AAEAAAAC/////////8c=',-2.0**74,0.0),
                ('product','AAEAAAAC/v///////8c=',-2.0**76,-float.fromhex('0x1.fffffep75'))]:
            req,expected = steps[name]
            self.assertEqual(req['blob'],blob)
            event = copy.deepcopy(expected['trace'][0])
            event['draws'][0][1] = struct.pack('>d',mutant).hex()
            diff = replay_difference(expected,dict(event=event,blob=blob),exact_blob=True)
            self.assertEqual(diff['category'],'replay:event')
            for limit,error,count in [(projected,ValueError,1),(projected-2.0**74,law.ref.h.DidNotReproduce,4)]:
                seen = []
                def body(tc):
                    x = tc.draw(law.ref.g.floats(width=32,max_value=-2.0**74))
                    seen.append(x)
                    if x<=limit:
                        raise ValueError('matched')
                with self.assertRaises(error):
                    law.ref.h.run(body,seed=0,database=None,test_cases=1,reproduce_blob=blob)
                self.assertEqual(seen,[projected]*count)
        # Replacing both results by the bound breaks the upward rounding case.
        event = copy.deepcopy(steps['above'][1]['trace'][0])
        for value,node in zip(event['draws'][0][:2],event['choice_nodes'][:2],strict=True):
            value[1] = struct.pack('>d',node['constraints']['max_value']).hex()
        req,expected = steps['above']
        diff = replay_difference(expected,dict(event=event,blob=req['blob']),exact_blob=True)
        self.assertEqual(diff['category'],'replay:event')
