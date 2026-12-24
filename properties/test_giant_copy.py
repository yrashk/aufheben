"""Keep transferred pairs, replay predicates and singleton boundaries distinct."""
import hashlib
import json
import os
import unittest

from affine_history import measure
from diffuse_copy_public import compare_products
from giant_copy import campaign
from recheck import cases, restore_seed
from test_masked_distance import PATHS
from test_wide_replay import DIRECTORY, report

CPP = ('cpp','cpp-adapted')
PAIR = ('identity','mapped','short','replay','repair','longer')
EDGE = ('cancel','inclusive','excluded')


def scores(seed, before):
    if seed:
        scores = dict(ada=[6]+[6 if seed == 1508101 else 2]*2+[0]*3,
                      pascal=[2]+[0]*5,fortran=[0]*6,kotlin=[2]*6,lua=[2]*6,cobol=[0]*6)
        if before:
            scores.update(zip(CPP, ([n]*3+[0]*3 for n in (2,3))))
    else:
        scores = dict(ada=[7,0,0],pascal=[2,0,0],fortran=[1,0,0],
                      kotlin=[3]*3,lua=[2]*3,cobol=[1]*3)
        if before:
            scores.update(zip(CPP, ([n,0,0] for n in (3,5))))
    return scores


class GiantCopy(unittest.TestCase):
    def test_histories(self):
        unique = set()
        for seed,tag in [(1508101,''),(1508257,'-fresh'),(0,'')]:
            rows,histories,digest = campaign(seed)
            unique.update(json.dumps(q,sort_keys=True) for h in histories for _,q,_ in h)
            slug = 'giant-copy' if seed else 'giant-copy-edge'
            names = PAIR if seed else EDGE
            size = 16 if seed else 7
            if seed:
                self.assertEqual({x['depth'] for x in rows},{True,False})
            public = compare_products(campaign,'giant-copy-public',seed)
            self.assertEqual(public,report(slug+'-public'+tag))
            self.assertEqual(public['subsets'],{n:dict(exact=size,total=size) for n in names})
            for before in (True,False):
                data = report(slug+('-before' if before else '')+tag)
                self.assertEqual((data['seed'],data['examples'],data['sha256']),(seed,rows,digest))
                self.assertEqual(set(data['workers']),PATHS)
                for path, groups in data['workers'].items():
                    self.assertEqual(set(groups),set(names))
                    for name,hits in zip(names,scores(seed,before).get(path,[size]*len(names))):
                        error = 'worker' if name in (*PAIR[:3],'cancel') else 'replay:error'
                        counts = {'exact':hits} if hits else {}
                        if hits<size:
                            counts[error] = size-hits
                            self.assertEqual(groups[name]['first']['difference']['category'],error)
                        self.assertEqual(groups[name]['counts'],counts,(seed,before,path,name))
            for path in CPP:
                if cmd := os.getenv('GIANT_'+path.upper().replace('-','_')):
                    self.assertEqual(measure(cmd,histories),data['workers'][path])
            if seed == 1508101:
                control = report('giant-copy-control')
                self.assertEqual(control['sha256'],digest)
                for name in PAIR:
                    category = 'generate:.draws' if name in PAIR[:3] else 'replay:event'
                    self.assertEqual(control['workers']['truncate'][name]['counts'],{'exact':3,category:13})
                    key = 'replay:event' if name == 'longer' else 'exact'
                    self.assertEqual(control['workers']['prefix'][name]['counts'],{key:16})
        self.assertEqual(len(unique),213)

    def test_streams(self):
        unique = set()
        for suffix,total in [('same',160),('history',496)]:
            data = report('giant-copy-'+suffix)
            self.assertEqual(set(data['workers']),set(CPP))
            count = 0
            for filename,source in data['sources'].items():
                payload = (DIRECTORY/filename).read_bytes()
                self.assertEqual(source['sha256'],hashlib.sha256(payload).hexdigest())
                inputs = [json.dumps(restore_seed(q),sort_keys=True) for _,q in cases(json.loads(payload),None)]
                unique.update(inputs)
                count += len(inputs)
                self.assertEqual(source['count'],len(inputs))
                for path in CPP:
                    self.assertEqual(data['workers'][path][filename],dict(errors=0,differences=0,matched=len(inputs)))
            self.assertEqual(count,total)
        self.assertEqual(len(unique),652)
        fresh = report('giant-copy-streams')
        self.assertEqual(fresh['seed'],1508423)
        for batch in fresh['batches']:
            self.assertEqual((batch['failures'],len(batch['inputs'])),(0,32))
            self.assertGreater(len({q['budget'] for q in batch['inputs']}),1)
        replay = report('giant-copy-replay')
        name = 'giant-copy-streams.json'
        self.assertEqual(replay['sources'],{name:hashlib.sha256((DIRECTORY/name).read_bytes()).hexdigest()})
        self.assertTrue(replay['exact_blob'])
        self.assertEqual(replay['workers'],{p:dict(changed=77,replays=77,skipped=83) for p in CPP})
