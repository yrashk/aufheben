"""Check the full score vectors, including workers with no supported subsets."""
import hashlib
import json
import os
import unittest

from affine_history import measure
from giant_boundary import campaign as boundary
from giant_translation import campaign
from masked_public import run
from recheck import cases, restore_seed
from test_masked_distance import PATHS
from test_wide_replay import DIRECTORY, report


def matches(path, name, old, edge):
    replay = name.endswith(('_repair','_replay'))
    if path in ('python','python-frontend','racket'):
        return True
    if path in ('ada','pascal','fortran'):
        return replay
    if path in ('cpp','cpp-adapted'):
        return edge or name.endswith('_raw') or name == 'span'
    if path != 'c':
        return edge and replay and path == 'cobol'
    if edge:
        if old:
            return '_192_inside' in name and name != 'high_192_inside_repair'
        return '_1088_outside' not in name
    return not old or name.startswith('near_')


class Giant(unittest.TestCase):
    def test_subsets(self):
        unique = set()
        for slug, seed, tag in [('translation',1507101,''), ('translation',1507257,'-fresh'),
                                ('boundary',0,'')]:
            edge = slug == 'boundary'
            rows, histories, digest = (boundary if edge else campaign)(seed)
            names = {n for n,*_ in histories[0]}
            self.assertEqual(len(names),24 if edge else 11)
            unique.update(json.dumps(q,sort_keys=True) for h in histories for _,q,_ in h)
            public = run(seed,giant=not edge,giant_edge=edge)
            self.assertEqual(public,report('giant-'+slug+'-public'+tag))
            self.assertEqual(public['subsets'],{n:dict(exact=len(rows),total=len(rows)) for n in names})
            for suffix in (('-before','') if edge else ('-before','-intermediate','')):
                old = suffix == '-before'
                data = report('giant-'+slug+suffix+tag)
                self.assertEqual((data['seed'],data['examples'],data['sha256']),(seed,rows,digest))
                self.assertEqual(set(data['workers']),PATHS)
                for path, groups in data['workers'].items():
                    self.assertEqual(set(groups),names)
                    for name, group in groups.items():
                        error = 'replay:error' if name.endswith(('_replay','_repair')) else 'worker'
                        if matches(path,name,old,edge) or (not suffix and path in ('cpp','cpp-adapted')):
                            expected = {'exact':len(rows)}
                        elif path == 'c' and not edge:
                            expected = {'exact':2,error:10}
                        else:
                            expected = {error:len(rows)}
                        self.assertEqual(group['counts'],expected,(path,name,seed,old))
            if cmd := os.getenv('GIANT_C'):
                self.assertEqual(measure(cmd,histories),data['workers']['c'])
            for path in ('cpp','cpp-adapted'):
                if cmd := os.getenv('GIANT_'+path.upper().replace('-','_')):
                    self.assertEqual(measure(cmd,histories),data['workers'][path])
            if seed == 1507101:
                self.check_mutations(digest,names)
                self.assertEqual(len(unique),132)
            elif not edge:
                self.assertEqual(len(unique),253)
        self.assertEqual(len(unique),277)

    def check_mutations(self, digest, names):
        controls = report('giant-translation-control')
        self.assertEqual(controls['sha256'],digest)
        for name in names:
            replay = name.endswith(('_repair','_replay'))
            self.assertEqual(controls['workers']['byte'][name]['counts'],
                             {'exact' if replay else 'generate:.choice_nodes':12})
            category = 'replay:tape' if replay else 'result.blob'
            if name == 'span' or name.endswith('_short'):
                expected = {'exact':12}
            elif name.startswith('far_'):
                expected = {category:10,'exact':2}
            else:
                expected = {category:12}
            self.assertEqual(controls['workers']['padding'][name]['counts'],expected)

    def test_archives(self):
        for slug, totals in [('history',(4657,4651)),('block-witnesses',(3,3))]:
            data = report('giant-'+slug)
            inputs = []
            for filename, source in data['sources'].items():
                payload = (DIRECTORY/filename).read_bytes()
                self.assertEqual(hashlib.sha256(payload).hexdigest(), source['sha256'])
                rows = [json.dumps(restore_seed(q),sort_keys=True) for _,q in cases(json.loads(payload),None)]
                inputs.extend(rows)
                self.assertEqual(source['count'],len(rows))
                self.assertEqual(data['workers']['c'][filename],dict(errors=0,differences=0,matched=len(rows)))
            self.assertEqual((len(inputs),len(set(inputs))),totals)
        fresh = report('giant-fresh')
        self.assertEqual(fresh['seed'],1507321)
        self.assertEqual(len({json.dumps(q,sort_keys=True) for _,q in cases(fresh,None)}),239)
        for batch in fresh['batches']:
            self.assertEqual((batch['failures'],len(batch['inputs'])),(0,48))
            self.assertGreater(len({q['budget'] for q in batch['inputs']}),1)
        replay = report('giant-replay')
        self.assertTrue(replay['exact_blob'])
        self.assertEqual(replay['workers'],dict(c=dict(changed=181,replays=181,skipped=59)))
        name = 'giant-fresh.json'
        self.assertEqual(replay['sources'],{name:hashlib.sha256((DIRECTORY/name).read_bytes()).hexdigest()})
