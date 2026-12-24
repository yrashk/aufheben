import hashlib
import json
import os
import unittest

from affine_history import measure
from filtered_precision_public import run
from recheck import cases, restore_seed
from residue_boundary import campaign as boundary
from residue_filter import campaign
from residue_wide import campaign as wide
from test_wide_replay import DIRECTORY, report


PATHS = {'pascal','fortran','cpp','cpp-adapted','c','python','python-frontend'}
PREVIOUS = {'pascal-before','cpp-before','adapted-before'}


class Residues(unittest.TestCase):
    def check(self, slug, sample, seed, paths, faults=None):
        rows, histories, digest = sample
        data = report(slug)
        self.assertEqual((data['examples'], data['seed'], data['sha256']), (rows, seed, digest))
        self.assertEqual(set(data['workers']), paths)
        for key, groups in data['workers'].items():
            self.assertEqual(set(groups), {s for s, *_ in histories[0]})
            for name, scores in groups.items():
                category = (faults or {}).get(key, {}).get(name, 'exact')
                self.assertEqual(scores['counts'], {category:len(rows)}, (slug,key,name))
                if category != 'exact':
                    self.assertEqual(scores['first']['index'], 0)
                    self.assertEqual(scores['first']['difference']['category'], category)
            worker = os.environ.get('RESIDUE_'+key.upper().replace('-', '_'))
            if worker and (faults is None or slug == "residue-boundary"):
                self.assertEqual(measure(worker, histories), groups)

    def test_projection(self):
        requests = set()
        for seed, tag in [(1503103,''), (1503299,'-fresh')]:
            for slug, generate, mode in [('residue-filter', campaign, 'residue'), ('residue-wide', wide, 'wide')]:
                sample = generate(seed)
                self.check(slug+tag, sample, seed, PATHS)
                names = [s for s, *_ in sample[1][0]]
                requests.update(json.dumps(q, sort_keys=True) for h in sample[1] for _, q, _ in h)
                public = run(seed, **{mode:True})
                self.assertEqual(public, report(slug+'-public'+tag))
                self.assertEqual(public['subsets'], {n:dict(exact=12,total=12) for n in names})
                if tag:
                    continue
                refused = {s:'replay:error' if s in ('replay','repair') else 'worker'
                           for s in names if s != 'generate'}
                previous = ['pascal'] if mode == 'residue' else ['pascal','cpp','cpp-adapted']
                self.check(slug+'-before', sample, seed, PATHS, dict.fromkeys(previous, refused))
                if mode == 'wide':
                    mutations = dict(raw=dict(mapped_short='generate:.verdict', mapped='generate:.verdict'),
                                     recorded=dict(mapped='result.blob'), accepted=dict(mapped='shrink:.accepted'))
                    self.check(slug+'-control', sample, seed, set(mutations), mutations)
        self.assertEqual(len(requests), 288)
        sample = boundary(0)
        previous = {k:{} for k in PREVIOUS}
        for step, q, _ in sample[1][0]:
            requests.add(json.dumps(q, sort_keys=True))
            for key in previous:
                replay = 'op' in q
                if key == 'pascal-before':
                    matched = replay and step.startswith(('negative_edge','negative_inside'))
                else:
                    matched = step.startswith(('negative_edge','negative_inside','positive_inside'))
                if not matched:
                    previous[key][step] = 'replay:error' if replay else 'worker'
        self.check('residue-boundary', sample, 0, PATHS | PREVIOUS, previous)
        self.assertEqual(len(requests), 306)

    def test_reruns(self):
        for law in ('joint-filter','affine-history','filtered-history','shifted-filter','cdf-window'):
            for tag in ('', '-fresh'):
                original, update = report(law+tag), report('pascal-'+law+tag)
                for key in ('examples','seed','sha256','hegeltest','libhegel'):
                    self.assertEqual(original[key], update[key])
                steps = next(iter(original['workers'].values()))
                self.assertEqual(update['workers'], {'pascal':{
                    s:dict(counts=dict(exact=len(update['examples']))) for s in steps}})
        archive = report('residue-history')
        inputs = []
        for filename, source in archive['sources'].items():
            data = (DIRECTORY/filename).read_bytes()
            self.assertEqual(hashlib.sha256(data).hexdigest(), source['sha256'])
            rows = [json.dumps(restore_seed(q),sort_keys=True) for _,q in cases(json.loads(data), None)]
            inputs.extend(rows)
            self.assertEqual(source['count'], len(rows))
            self.assertEqual(archive['workers']['before'][filename]['errors'], len(rows))
            for key in ('cpp','cpp-adapted','pascal'):
                self.assertEqual(archive['workers'][key][filename], dict(errors=0,differences=0,matched=len(rows)))
        self.assertEqual((len(inputs),len(set(inputs))), (867,852))
        fresh = report('pascal-scalar-fresh')
        self.assertEqual(fresh['seed'], 1503427)
        self.assertEqual([b['family'] for b in fresh['batches']],
                         ['shifted-window','shifted-divisible','divisible-window','mapped-window'])
        for batch in fresh['batches']:
            self.assertEqual((batch['failures'], len(batch['inputs'])), (0, 32))
            self.assertGreater(len({q['budget'] for q in batch['inputs']}), 1)
        replay = report('residue-replay')
        self.assertTrue(replay['exact_blob'])
        self.assertEqual(replay['workers'], dict.fromkeys(['pascal','cpp','cpp-adapted'],
                                                          dict(changed=96,replays=96,skipped=32)))
        name = 'pascal-scalar-fresh.json'
        self.assertEqual(replay['sources'], {name:hashlib.sha256((DIRECTORY/name).read_bytes()).hexdigest()})
