"""Pin each generation, replay and predicate change independently."""
import hashlib
import json
import os
import unittest

from affine_history import measure
from masked_boundary import campaign as boundary
from recheck import cases, restore_seed
from masked_distance import campaign
from masked_public import run
from test_wide_replay import DIRECTORY, report

PATHS = {'ada', 'pascal', 'fortran', 'python', 'python-frontend', 'c', 'cpp',
         'cpp-adapted', 'racket', 'kotlin', 'lua', 'cobol'}


class Masked(unittest.TestCase):
    def test_histories(self):
        requests = set()
        for slug, seeds in [('masked-distance', [1505101, 1505257]),
                            ('masked-compact', [1505101, 1505257]), ('masked-byte', [0])]:
            compact = slug == 'masked-compact'
            for i, seed in enumerate(seeds):
                rows, cases, digest = campaign(seed, compact)
                size = len(rows)
                names = {name for name, *_ in cases[0]}
                self.assertEqual(len(names), 6)
                requests.update(json.dumps(q, sort_keys=True) for h in cases for _, q, _ in h)
                tag = '-fresh' if i else ''
                current = report(slug+tag)
                public = run(seed, compact)
                self.assertEqual(public, report(slug+'-public'+tag))
                self.assertEqual(public['subsets'], {n:dict(exact=size,total=size) for n in names})
                stages = [] if i else ['before']
                if slug == 'masked-distance':
                    stages.append('intermediate')
                for stage in stages+['current']:
                    before = stage == 'before'
                    data = current if stage == 'current' else report(slug+'-'+stage+('' if before else tag))
                    self.assertEqual((data['examples'],data['seed'],data['sha256']), (rows,seed,digest))
                    self.assertEqual(set(data['workers']), PATHS)
                    for path, groups in data['workers'].items():
                        self.assertEqual(set(groups), names)
                        for name, row in groups.items():
                            generation = name in ('mask','reverse')
                            refused = 0
                            if path == 'cobol':
                                if before:
                                    if name.startswith('reverse') or (generation and not compact):
                                        refused = size
                                    elif seed:
                                        refused = 2
                                elif generation and stage == 'intermediate':
                                    refused = 4
                            expected = {'exact':size-refused} if refused < size else {}
                            if refused:
                                expected['worker' if generation else 'replay:error'] = refused
                                self.assertEqual(row['first']['difference']['error'], 'unsupported scalar request')
                            self.assertEqual(row['counts'], expected, (slug,path,name))
                for path in ('cobol','racket'):
                    if cmd := os.getenv('MASKED_'+path.upper()):
                        self.assertEqual(measure(cmd,cases), {n:dict(counts={'exact':size}) for n in names})
        self.assertEqual(len(requests),198)

    def test_low_byte(self):
        _, cases, digest = campaign(0)
        trace = cases[0][0][2]['trace']
        self.assertEqual(trace[0]['choice_nodes'][0]['value'], 204663)
        self.assertEqual(trace[-1]['choice_nodes'][0]['value'], 119)
        raw = {n['value'] for e in trace for n in e['choice_nodes'] or []}
        self.assertLess(len({v % 98304 for v in raw}),len(raw))
        controls = report('masked-byte-control')
        self.assertEqual(controls['sha256'],digest)
        for key, fault in [('unmasked','shrink:.accepted'),('collision','shrink:.choice_nodes')]:
            for name, *_ in cases[0]:
                expected = fault if name in ('mask','reverse') else 'exact'
                self.assertEqual(controls['workers'][key][name]['counts'],{expected:1})

    def test_reduced_boundary(self):
        rows, histories, digest = boundary(70)
        data = report('masked-boundary')
        public = run(70, boundary=True)
        self.assertEqual(public,report('masked-boundary-public'))
        self.assertEqual(public['subsets'], {n:dict(exact=1,total=1) for n,*_ in histories[0]})
        self.assertEqual((data['examples'],data['seed'],data['sha256']), (rows,70,digest))
        for path, refused in [('cobol-8da27154', {'expanded','centered','tail','widest','beyond'}),
                              ('cobol', {'tail','beyond'}), ('racket', set())]:
            groups = data['workers'][path]
            for name, *_ in histories[0]:
                outside = name in refused or (path.startswith('cobol') and (
                    '_513' in name or (path == 'cobol-8da27154' and '_512' in name)))
                category = 'replay:error' if name.endswith(('_replay','_repair')) else 'worker'
                self.assertEqual(groups[name]['counts'], {category if outside else 'exact':1})
            if cmd := os.getenv('MASKED_'+path.upper()):
                self.assertEqual(measure(cmd,histories),groups)

    def test_campaigns(self):
        paths = {'cobol','racket','kotlin','lua'}
        for slug, totals in [('same',(128,127)), ('history',(1507,1488))]:
            data = report('masked-'+slug)
            self.assertEqual(set(data['workers']),paths)
            inputs = []
            for name, source in data['sources'].items():
                payload = (DIRECTORY/name).read_bytes()
                self.assertEqual(hashlib.sha256(payload).hexdigest(),source['sha256'])
                requests = [json.dumps(restore_seed(q),sort_keys=True) for _,q in cases(json.loads(payload),None)]
                self.assertEqual(source['count'],len(requests))
                inputs.extend(requests)
                for path in paths:
                    self.assertEqual(data['workers'][path][name],dict(matched=len(requests),errors=0,differences=0))
            self.assertEqual((len(inputs),len(set(inputs))),totals)
        fresh = report('masked-fresh')
        self.assertEqual(fresh['seed'],1505423)
        for batch in fresh['batches']:
            self.assertEqual((batch['failures'],len(batch['inputs'])),(0,32))
            self.assertGreater(len({q['budget'] for q in batch['inputs']}),1)
        replay = report('masked-replay')
        self.assertTrue(replay['exact_blob'])
        self.assertEqual(replay['workers'],dict.fromkeys(paths,dict(changed=93,replays=93,skipped=35)))
        name = 'masked-fresh.json'
        self.assertEqual(replay['sources'],{name:hashlib.sha256((DIRECTORY/name).read_bytes()).hexdigest()})
