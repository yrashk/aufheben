"""Check typed recording transitions and account for shared parent requests."""
import hashlib
import json
import os
import unittest

from affine_history import measure
from diffuse_copy_public import compare_products
from recheck import cases, restore_seed
from test_masked_distance import PATHS
from test_wide_replay import DIRECTORY, report
from typed_slot import campaign, parent


class TypedSlot(unittest.TestCase):
    def test_law(self):
        unique,base = set(),set()
        for seed,suffix in [(1511101,''),(1511257,'-fresh'),(0,'-edge')]:
            rows,histories,digest = campaign(seed)
            _,previous,_ = parent(seed)
            base.update(json.dumps(q,sort_keys=True) for h in previous for _,q,_ in h)
            names = ['integer','replace','repair','ordinary'] + (['append'] if seed else [])
            size = 12 if seed else 1
            self.assertEqual(len(rows),size)
            bits = set()
            for row,h in zip(rows,histories,strict=True):
                self.assertEqual([name for name,*_ in h],names)
                index = row.get('size',0)
                old = h[0][1]['blob']
                rewritten = h[1][2]['result']['blob']
                self.assertNotEqual(old,rewritten)
                reference = h[0][2]['trace'][0]['choice_nodes']
                bit = reference[index]['value']
                bits.add(bit)
                for name,q,r in h:
                    request = json.dumps(q,sort_keys=True)
                    self.assertEqual(request in base,name=='ordinary')
                    unique.add(request)
                    event, = r['trace']
                    nodes = event['choice_nodes']
                    self.assertEqual(nodes[:index]+nodes[index+1:],reference[:index]+reference[index+1:])
                    self.assertEqual(event['verdict'],'pass' if name in ('ordinary','repair') else 'fail')
                    self.assertEqual(r['result']['blob'],old if name=='integer' else rewritten)
                    if name == 'append':
                        self.assertNotIn(q['blob'],(old,rewritten))
                    else:
                        self.assertEqual(q['blob'],rewritten if name=='ordinary' else old)
                    draw, = event['draws']
                    field = draw[1][0] if row.get('nested') else draw[index]
                    kind = int if name=='integer' else bool
                    self.assertIs(type(field),kind)
                    self.assertEqual(field,kind(bit))
                    self.assertIs(type(nodes[index]['value']),kind)
                    self.assertEqual(nodes[index]['type'],'integer' if kind is int else 'boolean')
                    self.assertIs(nodes[index]['was_forced'],name in ('replace','repair','append'))
            if seed:
                self.assertEqual(bits,{0,1})
                self.assertEqual({r['nested'] for r in rows},{True,False})
            public = compare_products(campaign,'typed-slot-public',seed)
            self.assertEqual(public,report('typed-slot-public'+suffix))
            self.assertEqual(public['subsets'],{name:dict(exact=size,total=size) for name in names})
            for stage in ('-before',''):
                data = report('typed-slot'+stage+suffix)
                self.assertEqual((data['seed'],data['examples'],data['sha256']),(seed,rows,digest))
                self.assertEqual(set(data['workers']),PATHS)
                for path,groups in data['workers'].items():
                    self.assertEqual(set(groups),set(names))
                    category = 'replay:error' if stage and path=='fortran' else 'exact'
                    for group in groups.values():
                        self.assertEqual(group['counts'],{category:size})
            if cmd := os.getenv('FORTRAN_WORKER'):
                self.assertEqual(measure(cmd,histories),data['workers']['fortran'])
            if seed == 1511101:
                mutants = report('typed-slot-control')
                self.assertEqual(mutants['sha256'],digest)
                for name in names:
                    self.assertEqual(mutants['workers']['numeric'][name]['counts'],{'replay:event':12})
                    key = 'exact' if name in ('ordinary','integer') else 'replay:tape'
                    self.assertEqual(mutants['workers']['record'][name]['counts'],{key:12})
        self.assertEqual((len(unique),len(unique&base),len(unique-base)),(124,25,99))

    def test_streams(self):
        same,replay = report('typed-slot-same'),report('typed-slot-replay')
        inputs = set()
        names = {'inner-streams.json','flag-release-streams.json','typed-slot-streams.json'}
        self.assertEqual(set(same['sources']),names)
        self.assertEqual(set(replay['sources']),names)
        for name,source in same['sources'].items():
            payload = (DIRECTORY/name).read_bytes()
            digest = hashlib.sha256(payload).hexdigest()
            self.assertEqual((source['count'],source['sha256']),(200,digest))
            self.assertEqual(replay['sources'][name],digest)
            data = json.loads(payload)
            if name.startswith('typed-slot'):
                self.assertEqual(data['seed'],1511423)
                for batch in data['batches']:
                    self.assertEqual((batch['failures'],len(batch['inputs'])),(0,40))
                    self.assertGreater(len({q['budget'] for q in batch['inputs']}),1)
            inputs.update(json.dumps(restore_seed(q),sort_keys=True) for _,q in cases(data,None))
            self.assertEqual(same['workers']['fortran'][name],dict(errors=0,differences=0,matched=200))
        self.assertEqual(len(inputs),600)
        self.assertTrue(replay['exact_blob'])
        self.assertEqual(replay['workers'],dict(fortran=dict(changed=265,replays=265,skipped=335)))
