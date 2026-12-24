import hashlib
import json
import os
import unittest

from affine_history import measure
from filtered_precision_public import run
from joint_boundary import campaign as boundary
from joint_filter import campaign
from recheck import cases, restore_seed
from test_wide_replay import DIRECTORY, report

PATHS = {'c', 'cpp', 'cpp-adapted', 'python', 'python-frontend', 'fortran'}
STEPS = 'combined generate split_short split mapped_short mapped replay repair'.split()


class JointFilter(unittest.TestCase):
    def check_batch(self, slug, sample, workers, seed):
        rows, histories, digest = sample
        batch = report(slug)
        self.assertEqual((batch['seed'], batch['examples'], batch['sha256']), (seed, rows, digest))
        self.assertEqual(set(batch['workers']), workers)
        for key, groups in batch['workers'].items():
            self.assertEqual(set(groups), {n for n, *_ in histories[0]})
            for name, group in groups.items():
                self.assertEqual(sum(group['counts'].values()), len(rows))
                if key in PATHS and not (slug.endswith('-before') and key == 'fortran'):
                    self.assertEqual(group, dict(counts=dict(exact=len(rows))))
                elif 'first' in group:
                    self.assertIn(group['first']['difference']['category'], group['counts'])
        if os.environ.get('FORTRAN_WORKER') and slug in ('joint-filter','joint-filter-fresh','joint-boundary'):
            self.assertEqual(measure(os.environ['FORTRAN_WORKER'], histories), batch['workers']['fortran'])
        return batch['workers']

    def test_laws(self):
        unique = set()
        for seed, tag in [(1502603, ''), (1502791, '-fresh')]:
            sample = campaign(seed)
            self.check_batch('joint-filter'+tag, sample, PATHS, seed)
            unique.update(json.dumps(q, sort_keys=True) for h in sample[1] for _, q, _ in h)
            public = run(seed, joint=True)
            self.assertEqual(public, report('joint-filter-public'+tag))
            self.assertEqual(public['subsets'], {n: dict(exact=12, total=12) for n in STEPS})
            if tag:
                continue
            old = self.check_batch('joint-filter-before', sample, PATHS, seed)['fortran']
            for name in STEPS:
                category = ('generate:.verdict' if name == 'generate' else
                            'exact' if name in ('replay', 'repair') else 'worker')
                self.assertEqual(old[name]['counts'], {category: 12})
            misses = dict(parity=[0,0,8,12,8,12,0,0], divisor=[12,0,11,12,11,12,0,0],
                          adoption=[12,0,0,12,0,12,0,0])
            controls = self.check_batch('joint-filter-control', sample, set(misses), seed)
            for kind, failures in misses.items():
                category = 'shrink:.accepted' if kind == 'adoption' else 'generate:.verdict'
                for step, count in zip(STEPS, failures, strict=True):
                    scores = controls[kind][step]['counts']
                    self.assertEqual((scores.get(category, 0), scores.get('exact', 0)), (count, 12-count))
        self.assertEqual(len(unique), 192)
        sample = boundary(0)
        before = self.check_batch('joint-boundary', sample, PATHS | {'before'}, 0)['before']
        for name, q, _ in sample[1][0]:
            unique.add(json.dumps(q, sort_keys=True))
            category = 'generate:.verdict' if name.startswith('even') else 'exact'
            self.assertEqual(before[name]['counts'], {category: 1})
        self.assertEqual(len(unique), 198)

    def test_history(self):
        for law in ('affine-history', 'filtered-history', 'shifted-filter', 'cdf-window'):
            for tag in ('', '-fresh'):
                old, new = report(law+tag), report('fortran-'+law+tag)
                for k in ('examples','seed','sha256','hegeltest','libhegel'):
                    self.assertEqual(old[k], new[k])
                groups = next(iter(old['workers'].values()))
                self.assertEqual(new['workers'], {'fortran': {
                    n: dict(counts=dict(exact=len(old['examples']))) for n in groups}})
        archive = report('fortran-scalar-history')
        inputs = []
        for filename, info in archive['sources'].items():
            raw = (DIRECTORY/filename).read_bytes()
            self.assertEqual(hashlib.sha256(raw).hexdigest(), info['sha256'])
            rows = [json.dumps(restore_seed(q), sort_keys=True) for _, q in cases(json.loads(raw), None)]
            self.assertEqual(len(rows), info['count'])
            inputs.extend(rows)
            self.assertEqual(archive['workers']['before'][filename]['errors'], len(rows))
            self.assertEqual(archive['workers']['fortran'][filename],
                             dict(matched=len(rows), errors=0, differences=0))
        self.assertEqual((len(inputs),len(set(inputs))), (739,725))

    def test_fresh(self):
        fresh = report('fortran-scalar-fresh')
        self.assertEqual(fresh['seed'], 1502957)
        self.assertEqual([b['family'] for b in fresh['batches']],
                         ['shifted-window','shifted-divisible','divisible-window','mapped-window'])
        for batch in fresh['batches']:
            self.assertEqual((batch['failures'], len(batch['inputs'])), (0, 32))
            self.assertGreater(len({q['budget'] for q in batch['inputs']}), 1)
        replay = report('fortran-scalar-replay')
        self.assertTrue(replay['exact_blob'])
        self.assertEqual(replay['workers'], {'fortran': dict(changed=94, replays=94, skipped=34)})
        filename = 'fortran-scalar-fresh.json'
        self.assertEqual(replay['sources'], {filename: hashlib.sha256((DIRECTORY/filename).read_bytes()).hexdigest()})
