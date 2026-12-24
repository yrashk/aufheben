"""Check the new generation paths and preserve the earlier window cohorts."""
import hashlib
import json
import os
import unittest

from affine_history import measure
from cancel_boundary import campaign as cancellation_edge
from cancel_filter import campaign as cancellation
from divisor_edge import campaign as edge
from filtered_precision_public import run
from projected_health import campaign as blocked
from projected_release import campaign
from recheck import cases, restore_seed
from test_wide_replay import DIRECTORY, report

PATHS = {'ada','pascal','fortran','c','cpp','cpp-adapted','python','python-frontend'}


class Release(unittest.TestCase):
    def check_batch(self, slug, sample, seed, paths, faults=None):
        rows, histories, digest = sample
        data = report(slug)
        self.assertEqual((data['seed'],data['examples'],data['sha256']), (seed,rows,digest))
        self.assertEqual(set(data['workers']), paths)
        for key, groups in data['workers'].items():
            self.assertEqual(set(groups), {name for name, *_ in histories[0]})
            for name, group in groups.items():
                counts = (faults or {}).get(key, {}).get(name, {'exact':len(rows)})
                self.assertEqual(group['counts'], counts, (slug,key,name))
                if set(counts) != {'exact'}:
                    self.assertIn(group['first']['difference']['category'], set(counts)-{'exact'})
            if not faults and (worker := os.getenv('RELEASE_'+key.upper().replace('-', '_'))):
                self.assertEqual(measure(worker,histories), groups)

    def test_generation(self):
        requests = set()
        for seed, tag in [(1504301,''), (1504417,'-fresh')]:
            sample = campaign(seed)
            self.check_batch('projected-release'+tag, sample, seed, PATHS)
            names = {'generate','parity','divisor','odd_strict','odd_empty','residue_strict','residue_empty'}
            self.assertEqual({name for name,*_ in sample[1][0]}, names)
            requests.update(json.dumps(q,sort_keys=True) for h in sample[1] for _,q,_ in h)
            public = run(seed, release=True)
            self.assertEqual(public, report('projected-release-public'+tag))
            self.assertEqual(public['subsets'], {n:dict(exact=4,total=4) for n in names})
            if not tag:
                faults = {'fortran':{n:dict(worker=4) for n in names},
                          'c':{'divisor':dict(worker=1,exact=3)}}
                self.check_batch('projected-release-before', sample, seed, PATHS, faults)
                misses = {'parity':['parity','odd_empty','odd_strict'],
                          'divisor':['divisor','residue_empty','residue_strict']}
                errors = {k:{n:{'generate:.verdict':4} for n in steps} for k,steps in misses.items()}
                self.check_batch('projected-release-control', sample, seed, set(errors), errors)
        self.assertEqual(len(requests),56)

    def test_divisor(self):
        sample = edge(0)
        self.check_batch('divisor-edge', sample, 0, PATHS)
        failures = {'c':{}, 'fortran':{}}
        for name, *_ in sample[1][0]:
            error = 'replay:error' if name.endswith(('_replay','_repair')) else 'worker'
            if not name.startswith('zero_127_inside'):
                failures['fortran'][name] = {error:1}
            if '_191_outside' in name:
                failures['c'][name] = {error:1}
        self.check_batch('divisor-edge-before', sample, 0, PATHS, failures)
        public = run(0, edge=True)
        self.assertEqual(public, report('divisor-edge-public'))
        self.assertEqual(public['subsets'], {n:dict(exact=1,total=1) for n,*_ in sample[1][0]})
        self.assertEqual(len({json.dumps(q,sort_keys=True) for _,q,_ in sample[1][0]}),48)

    def test_existing_windows(self):
        for slug, generate, seeds in [('cancel-boundary',cancellation_edge,[0]),
                                      ('cancel-filter',cancellation,[1503601,1503757]),
                                      ('projected-health',blocked,[1504301,1504417])]:
            for seed, tag in zip(seeds, ['', '-fresh']):
                sample = generate(seed)
                self.assertEqual(report(slug+tag)['sha256'], sample[2])
                self.check_batch('fortran-'+slug+tag, sample, seed, {'fortran'})

    def test_archives(self):
        for slug, counts in [('history',(1379,1362)),('same',(128,126))]:
            data = report('release-'+slug)
            inputs = []
            for filename, source in data['sources'].items():
                payload = (DIRECTORY/filename).read_bytes()
                self.assertEqual(hashlib.sha256(payload).hexdigest(), source['sha256'])
                rows = [json.dumps(restore_seed(q),sort_keys=True) for _,q in cases(json.loads(payload),None)]
                inputs.extend(rows)
                self.assertEqual(source['count'],len(rows))
                for key in ('c','fortran'):
                    self.assertEqual(data['workers'][key][filename],dict(errors=0,differences=0,matched=len(rows)))
            self.assertEqual((len(inputs),len(set(inputs))),counts)
        fresh = report('release-fresh')
        self.assertEqual(fresh['seed'],1504699)
        for batch in fresh['batches']:
            self.assertEqual((batch['failures'],len(batch['inputs'])),(0,32))
            self.assertGreater(len({q['budget'] for q in batch['inputs']}),1)
        replay = report('release-replay')
        self.assertTrue(replay['exact_blob'])
        self.assertEqual(replay['workers'],dict.fromkeys(['c','fortran'],dict(changed=96,replays=96,skipped=32)))
        name = 'release-fresh.json'
        self.assertEqual(replay['sources'],{name:hashlib.sha256((DIRECTORY/name).read_bytes()).hexdigest()})
