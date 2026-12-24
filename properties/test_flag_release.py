"""Pin force, release and changed predicates separately from chained replay."""
import hashlib
import json
import os
import unittest

from affine_history import measure
from diffuse_copy_public import compare_products
from flag_chain import chain
from flag_release import campaign
from recheck import cases, restore_seed
from test_masked_distance import PATHS
from test_wide_replay import DIRECTORY, report

STEPS = ('generate','original','force','short','release','stale','repair')
EDGE = ('original','force','release','stale','repair')


class FlagRelease(unittest.TestCase):
    def test_law(self):
        unique = set()
        for seed,suffix in [(1510101,''),(1510257,'-fresh'),(0,'')]:
            rows,histories,digest = campaign(seed)
            size,names = (12,STEPS) if seed else (1,EDGE)
            slug = 'flag-release' if seed else 'flag-release-edge'
            self.assertEqual(len(rows),size)
            directions = set()
            if seed:
                self.assertEqual({r['nested'] for r in rows},{True,False})
                self.assertGreater(len({h[0][1]['budget'] for h in histories}),1)
            for row,h in zip(rows,histories,strict=True):
                self.assertEqual(tuple(n for n,*_ in h),names)
                unique.update(json.dumps(q,sort_keys=True) for _,q,_ in h)
                checks = {n:(q,r) for n,q,r in h}
                original = checks['original'][0]['blob']
                rewritten = checks['force'][1]['result']['blob']
                self.assertNotEqual(original,rewritten)
                if seed:
                    self.assertEqual(checks['short'][1],checks['force'][1])
                    self.assertNotIn(checks['short'][0]['blob'],(original,rewritten))
                pivot = row.get('size',0)
                event, = checks['original'][1]['trace']
                nodes = event['choice_nodes']
                bit = nodes[pivot]['value']
                directions.add(bit)
                for name in EDGE:
                    q,r = checks[name]
                    event, = r['trace']
                    self.assertEqual(event['verdict'],'pass' if name in ('stale','repair') else 'fail')
                    self.assertEqual(q['blob'],rewritten if name in ('release','repair') else original)
                    self.assertEqual(r['result']['blob'],rewritten if name in ('force','release','repair') else original)
                    after = event['choice_nodes']
                    self.assertEqual(after[:pivot]+after[pivot+1:],nodes[:pivot]+nodes[pivot+1:])
                    self.assertIs(after[pivot]['value'],bit if name in ('original','stale') else not bit)
                    self.assertIs(after[pivot]['was_forced'],name=='force')
            if seed:
                self.assertEqual(directions,{True,False})
            public = compare_products(campaign,'flag-release-public',seed)
            self.assertEqual(public,report(slug+'-public'+suffix))
            self.assertEqual(public['subsets'],{n:dict(total=size,exact=size) for n in names})
            for stage in ('-before',''):
                data = report(slug+stage+suffix)
                self.assertEqual((data['seed'],data['examples'],data['sha256']),(seed,rows,digest))
                self.assertEqual(set(data['workers']),PATHS)
                for path,groups in data['workers'].items():
                    self.assertEqual(set(groups),set(names))
                    for name,group in groups.items():
                        error = 'worker' if name=='generate' else 'replay:error'
                        refused = path=='fortran' or (stage and path=='pascal')
                        self.assertEqual(group['counts'],{error if refused else 'exact':size})
            linked = report('flag-chain'+(suffix if seed else '-edge'))
            self.assertEqual((linked['seed'],linked['examples'],linked['parent_sha256']),(seed,rows,digest))
            self.assertEqual(set(linked['workers']),PATHS)
            for path,groups in linked['workers'].items():
                self.assertEqual(set(groups),{'force','short'} if seed else {'force'})
                for name,group in groups.items():
                    key = name+':replay:error' if path=='fortran' else 'exact'
                    self.assertEqual(group['counts'],{key:size})
            for source,base,runner,key in [('flag-release',data,measure,'sha256'),
                                           ('flag-chain',linked,chain,'parent_sha256')]:
                current = report('fortran-'+source+(suffix if seed else '-edge'))
                for attr in ('seed','examples','hegeltest','libhegel',key):
                    self.assertEqual(current[attr],base[attr])
                self.assertEqual(current['workers'],{'fortran':base['workers']['python']})
                if cmd := os.getenv('FORTRAN_WORKER'):
                    self.assertEqual(runner(cmd,histories),current['workers']['fortran'])
            if cmd := os.getenv('RESIDUE_PASCAL'):
                self.assertEqual(measure(cmd,histories),data['workers']['pascal'])
                self.assertEqual(chain(cmd,histories),linked['workers']['pascal'])
            if seed == 1510101:
                control = report('flag-release-control')
                self.assertEqual(control['sha256'],digest)
                for name in names:
                    key = 'replay:tape' if name in ('force','short') else 'exact'
                    self.assertEqual(control['workers']['echo'][name]['counts'],{key:size})
                    counts = {'replay:event':6,'exact':6} if name in ('stale','repair') else {'exact':12}
                    self.assertEqual(control['workers']['upper'][name]['counts'],counts)
        self.assertEqual(len(unique),173)

    def test_streams(self):
        same,replay = report('flag-release-same'),report('flag-release-replay')
        inputs = set()
        self.assertEqual(set(same['sources']),{'inner-streams.json','flag-release-streams.json'})
        for name,source in same['sources'].items():
            payload = (DIRECTORY/name).read_bytes()
            digest = hashlib.sha256(payload).hexdigest()
            self.assertEqual((source['count'],source['sha256']),(200,digest))
            self.assertEqual(replay['sources'][name],digest)
            data = json.loads(payload)
            if name.startswith('flag-release'):
                self.assertEqual(data['seed'],1510423)
                for batch in data['batches']:
                    self.assertEqual((batch['failures'],len(batch['inputs'])),(0,40))
                    self.assertGreater(len({q['budget'] for q in batch['inputs']}),1)
            inputs.update(json.dumps(restore_seed(q),sort_keys=True) for _,q in cases(data,None))
            self.assertEqual(same['workers']['pascal'][name],dict(errors=0,differences=0,matched=200))
        self.assertEqual(len(inputs),400)
        self.assertTrue(replay['exact_blob'])
        self.assertEqual(replay['workers'],dict(pascal=dict(changed=179,replays=179,skipped=221)))
