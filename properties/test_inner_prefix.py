"""Require nested prefix order, replay cursor alignment and exact tape edits."""
import hashlib
import importlib
import json
import os
import unittest

from affine_history import measure
from diffuse_copy_public import compare_products
import flag_errors
from inner_prefix import campaign
from recheck import cases, restore_seed
from test_masked_distance import PATHS
from test_wide_replay import DIRECTORY, report

LIVE = {'ada':'ADA_WORKER','cpp':'GIANT_CPP','cpp-adapted':'GIANT_CPP_ADAPTED'}
PAIR = ('overwrite','extend','discard','inside','below','above')
EDGE = ('opposite','integer','empty','aligned','repair')
ARCHIVES = {'forced-product':'forced_product','flag-runs':'flag_runs',
            'flag-errors':'flag_errors','wide-flag-runs':'wide_flag_runs',
            'projection-edges':'projection_edges','projection-release':'projection_generation',
            'giant-copy':'giant_copy','giant-copy-edge':'giant_copy'}


class InnerPrefix(unittest.TestCase):
    def check_live(self, data, histories, run=measure):
        for path,var in LIVE.items():
            if cmd := os.getenv(var):
                self.assertEqual(run(cmd,histories),data['workers'][path],(path,data['seed']))

    def check_additions(self, slug, suffix, parent, histories, run=measure):
        for path,var in [('pascal','RESIDUE_PASCAL'),('fortran','FORTRAN_WORKER')]:
            data = report(path+'-'+slug+suffix)
            for key in ('examples','seed','sha256','hegeltest','libhegel'):
                self.assertEqual(data[key],parent[key])
            self.assertEqual(set(data['workers']),{path})
            groups = data['workers'][path]
            expected = parent['workers']['ada']
            self.assertEqual(set(groups),set(expected))
            for name, group in groups.items():
                self.assertEqual(group['counts'],expected[name]['counts'])
                if 'first' in expected[name]:
                    self.assertEqual(group['first']['index'],expected[name]['first']['index'])
            if cmd := os.getenv(var):
                self.assertEqual(run(cmd,histories),groups,(slug,suffix))

    def test_law(self):
        requests = set()
        for seed,tag in [(1509101,''),(1509257,'-fresh'),(0,'')]:
            slug = 'inner-prefix' if seed else 'inner-prefix-edge'
            rows,histories,digest = campaign(seed)
            names,size = (PAIR,12) if seed else (EDGE,1)
            self.assertEqual(len(rows),size)
            if seed:
                self.assertEqual({r['nested'] for r in rows},{True,False})
            for row,history in zip(rows,histories,strict=True):
                self.assertEqual(tuple(n for n,*_ in history),names)
                if seed:
                    self.assertEqual(len({q['blob'] for _,q,_ in history}),3)
                    self.assertEqual(len({r['result']['blob'] for _,_,r in history}),1)
                for name,q,r in history:
                    requests.add(json.dumps(q,sort_keys=True))
                    event, = r['trace']
                    self.assertEqual(event['verdict'],'pass' if name in ('above','below','repair') else 'fail')
                    if seed:
                        n = row['size']
                        nodes = event['choice_nodes']
                        self.assertEqual([c['was_forced'] for c in nodes],[True]*n+[False]*2+[True]*n)
                        self.assertIs(nodes[n]['value'],row['flag'])
                        self.assertEqual(nodes[n+1]['value'],row['x'])
            public = compare_products(campaign,'inner-prefix-public',seed)
            self.assertEqual(public,report(slug+'-public'+tag))
            self.assertEqual(public['subsets'],{n:dict(exact=size,total=size) for n in names})
            for stage in ('-before',''):
                data = report(slug+stage+tag)
                self.assertEqual((data['seed'],data['examples'],data['sha256']),(seed,rows,digest))
                self.assertEqual(set(data['workers']),PATHS)
                for path,groups in data['workers'].items():
                    self.assertEqual(set(groups),set(names))
                    for name,group in groups.items():
                        refused = path in ('pascal','fortran') or (stage and path in LIVE and
                                  (path == 'ada' or name != 'aligned'))
                        self.assertEqual(group['counts'],{'replay:error' if refused else 'exact':size})
            self.check_live(data,histories)
            self.check_additions(slug,tag,data,histories)
            if seed == 1509101:
                control = report('inner-prefix-control')
                self.assertEqual(control['sha256'],digest)
                for name in names:
                    category = 'replay:event' if name in ('inside','below') else 'exact'
                    self.assertEqual(control['workers']['prefix'][name]['counts'],{category:12})
                    self.assertEqual(control['workers']['echo'][name]['counts'],{'replay:tape':12})
        self.assertEqual(len(requests),149)

    def test_retained_subsets(self):
        unique = set()
        for slug,module in ARCHIVES.items():
            for suffix in ([''] if slug.endswith('-edge') else ['','-fresh']):
                data = report('inner-'+slug+suffix)
                seed = data['seed']
                source = slug+('-'+str(seed) if slug == 'projection-release' else suffix)
                parent = report(source)
                self.assertEqual(data['sha256'],parent['sha256'])
                self.assertEqual(set(data['workers']),set(LIVE))
                if slug == 'flag-errors':
                    rows,base,histories = flag_errors.examples(seed)
                    self.assertEqual(data['parent_sha256'],base)
                    digest = flag_errors.digest_cases(histories)
                    run = flag_errors.measure
                    unique.update(json.dumps(q,sort_keys=True) for _,_,edits in histories for _,q in edits)
                else:
                    rows,histories,digest = importlib.import_module(module).campaign(seed)
                    run = measure
                    unique.update(json.dumps(q,sort_keys=True) for h in histories for _,q,_ in h)
                self.assertEqual((rows,digest),(data['examples'],data['sha256']))
                for path,groups in data['workers'].items():
                    self.assertEqual(set(groups),set(parent['workers']['python']))
                    for name,group in groups.items():
                        expected = {'refused' if slug=='flag-errors' else 'exact':len(rows)}
                        if slug=='giant-copy' and path=='ada':
                            error = 'worker' if name in ('identity','mapped','short') else 'replay:error'
                            expected = {'exact':6,error:10}
                        self.assertEqual(group['counts'],expected,(path,slug,name,seed))
                self.check_live(data,histories,run)
                self.check_additions(slug,suffix,data,histories,run)
        self.assertEqual(len(unique),877)

    def test_fresh(self):
        data = report('inner-streams')
        self.assertEqual(data['seed'],1509423)
        for batch in data['batches']:
            self.assertEqual((batch['failures'],len(batch['inputs'])),(0,40))
            self.assertGreater(len({q['budget'] for q in batch['inputs']}),1)
        self.assertEqual(len({json.dumps(restore_seed(q),sort_keys=True) for _,q in cases(data,None)}),200)
        name = 'inner-streams.json'
        digest = hashlib.sha256((DIRECTORY/name).read_bytes()).hexdigest()
        same = report('inner-same')
        self.assertEqual(same['sources'][name],dict(sha256=digest,count=200,start=0))
        self.assertEqual(same['workers'],{p:{name:dict(matched=200,differences=0,errors=0)} for p in LIVE})
        replay = report('inner-replay')
        self.assertTrue(replay['exact_blob'])
        self.assertEqual(replay['sources'],{name:digest})
        self.assertEqual(replay['workers'],{p:dict(replays=84,changed=84,skipped=116) for p in LIVE})
