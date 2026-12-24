"""Guard the cancellation histories, their independent scores and Ada replay."""
import hashlib
import json
import os
import unittest

from affine_history import measure
from cancel_boundary import campaign as boundary
from cancel_filter import campaign
from filtered_precision_public import run
from recheck import cases, restore_seed
from test_wide_replay import DIRECTORY, report


class Cancellation(unittest.TestCase):
    def test_cancellation(self):
        requests = set()
        for seed, tag in [(1503601, ''), (1503757, '-fresh')]:
            rows, histories, digest = campaign(seed)
            names = ['mapped_short', 'mapped', 'replay', 'repair']
            self.assertEqual(len(rows), 12)
            for history in histories:
                self.assertEqual([name for name, *_ in history], names)
                requests.update(json.dumps(q, sort_keys=True) for _, q, _ in history)
            public = run(seed, cancel=True)
            self.assertEqual(public, report('cancel-filter-public'+tag))
            self.assertEqual(public['subsets'], {s:dict(exact=12, total=12) for s in names})
            for suffix in ([tag] if tag else ['', '-before', '-control']):
                batch = report('cancel-filter'+suffix)
                self.assertEqual((batch['seed'], batch['sha256'], batch['examples']), (seed, digest, rows))
                mutations = dict(raw=dict(mapped_short='generate:.verdict', mapped='generate:.verdict'),
                                 recorded=dict(mapped='result.blob'), accepted=dict(mapped='shrink:.accepted'))
                workers = batch['workers']
                self.assertEqual(set(workers), set(mutations) if suffix == '-control' else
                                 {'ada','pascal','fortran','c','python','python-frontend','cpp','cpp-adapted'})
                for key, groups in workers.items():
                    self.assertEqual(set(groups), set(names))
                    for step, score in groups.items():
                        replay = step in ('replay','repair')
                        error = 'replay:error' if replay else 'worker'
                        expected = {mutations.get(key, {}).get(step, 'exact'):12}
                        if key in ('fortran','pascal') or (key == 'ada' and suffix == '-before' and not replay):
                            expected = {error:12}
                        elif key == 'c':
                            expected = {'exact':3, error:9}
                        self.assertEqual(score['counts'], expected, (key, step))
                        if expected != {'exact':12}:
                            self.assertIn(score['first']['difference']['category'], set(expected)-{'exact'})
            update = report('wide-cancel-filter'+tag)
            self.assertEqual((update['seed'], update['sha256'], update['examples']), (seed, digest, rows))
            self.assertEqual(set(update['workers']), {'c','cpp'})
            for key, groups in update['workers'].items():
                self.assertEqual(groups, {name:dict(counts=dict(exact=12)) for name in names})
                if command := os.getenv('CANCEL_'+key.upper()):
                    self.assertEqual(measure(command, histories), groups)
            if os.getenv('ADA_WORKER'):
                self.assertEqual(measure(os.environ['ADA_WORKER'], histories),
                                 report('cancel-filter'+tag)['workers']['ada'])
        self.assertEqual(len(requests), 96)

    def test_reruns(self):
        for law in ('joint-filter','affine-history','filtered-history','shifted-filter','cdf-window','residue-filter','residue-wide'):
            for tag in ('', '-fresh'):
                original, update = report(law+tag), report('ada-'+law+tag)
                for key in ('examples','seed','sha256','hegeltest','libhegel'):
                    self.assertEqual(original[key], update[key])
                steps = next(iter(original['workers'].values()))
                self.assertEqual(update['workers'], {'ada':{
                    s:dict(counts=dict(exact=len(update['examples']))) for s in steps}})
        archive = report('ada-scalar-history')
        inputs = []
        for filename, source in archive['sources'].items():
            data = (DIRECTORY/filename).read_bytes()
            self.assertEqual(hashlib.sha256(data).hexdigest(), source['sha256'])
            rows = [json.dumps(restore_seed(q),sort_keys=True) for _,q in cases(json.loads(data), None)]
            inputs.extend(rows)
            self.assertEqual(source['count'], len(rows))
            self.assertEqual(archive['workers']['before'][filename]['errors'], len(rows))
            self.assertEqual(archive['workers']['ada'][filename],
                             dict(errors=0, differences=0, matched=len(rows)))
        self.assertEqual((len(inputs),len(set(inputs))), (995,980))
        fresh = report('ada-scalar-fresh')
        self.assertEqual(fresh['seed'], 1503889)
        self.assertEqual([b['family'] for b in fresh['batches']],
                         ['shifted-window','shifted-divisible','divisible-window','mapped-window'])
        for batch in fresh['batches']:
            self.assertEqual((batch['failures'], len(batch['inputs'])), (0, 32))
            self.assertGreater(len({q['budget'] for q in batch['inputs']}), 1)
        replay = report('ada-scalar-replay')
        self.assertTrue(replay['exact_blob'])
        self.assertEqual(replay['workers'], {'ada':dict(changed=91, replays=91, skipped=37)})
        name = 'ada-scalar-fresh.json'
        self.assertEqual(replay['sources'], {name:hashlib.sha256((DIRECTORY/name).read_bytes()).hexdigest()})

    def test_scalar_boundary(self):
        rows, histories, digest = boundary(0)
        names = {name for name, *_ in histories[0]}
        self.assertEqual(len(names), 48)
        self.assertEqual(len({json.dumps(q, sort_keys=True) for _, q, _ in histories[0]}), 48)
        public = run(0, boundary=True)
        self.assertEqual(public, report('cancel-boundary-public'))
        self.assertEqual(public['subsets'], {name:dict(exact=1, total=1) for name in names})
        for tag in ['-before', '', '-control']:
            batch = report('cancel-boundary'+tag)
            self.assertEqual((batch['seed'], batch['sha256'], batch['examples']), (0, digest, rows))
            workers = batch['workers']
            self.assertEqual(set(workers), {'wrap'} if tag == '-control' else
                             {'ada','pascal','fortran','c','python','python-frontend','cpp','cpp-adapted'})
            limits = {'pascal':{'small'}, 'fortran':{'small','divisor'}}
            if tag == '-before':
                limits.update(c={'small','divisor'}, cpp={'small'})
            for key, groups in workers.items():
                self.assertEqual(set(groups), names)
                for name, score in groups.items():
                    _, case, *op = name.split('_')
                    expected = 'exact'
                    if key in limits and case not in limits[key]:
                        expected = 'replay:error' if op else 'worker'
                    if key == 'wrap' and case == 'limb':
                        expected = 'replay:error' if op else 'generate:.verdict'
                    self.assertEqual(score['counts'], {expected:1}, (key,name))
                    if expected != 'exact':
                        self.assertEqual(score['first']['difference']['category'], expected)
                command = os.getenv('CANCEL_'+key.upper().replace('-', '_'))
                if command and tag != '-before':
                    self.assertEqual(measure(command, histories), groups)

    def test_wide_archives(self):
        for slug, counts in [('history',(1123,1108)), ('comparison',(128,126))]:
            data = report('c-wide-'+slug)
            inputs = []
            for filename, source in data['sources'].items():
                payload = (DIRECTORY/filename).read_bytes()
                self.assertEqual(source['sha256'], hashlib.sha256(payload).hexdigest())
                rows = [json.dumps(restore_seed(q), sort_keys=True) for _,q in cases(json.loads(payload), None)]
                inputs.extend(rows)
                self.assertEqual(source['count'], len(rows))
                for key in ('c','cpp'):
                    self.assertEqual(data['workers'][key][filename], dict(errors=0,differences=0,matched=len(rows)))
            self.assertEqual((len(inputs),len(set(inputs))), counts)
        fresh = report('c-wide-fresh')
        self.assertEqual(fresh['seed'], 1504163)
        for batch in fresh['batches']:
            self.assertEqual((batch['failures'], len(batch['inputs'])), (0,32))
            self.assertGreater(len({q['budget'] for q in batch['inputs']}), 1)
        replay = report('c-wide-replay')
        self.assertTrue(replay['exact_blob'])
        self.assertEqual(replay['workers'], dict.fromkeys(['c','cpp'],dict(changed=93,replays=93,skipped=35)))
        self.assertEqual(replay['sources']['c-wide-fresh.json'],
                         data['sources']['c-wide-fresh.json']['sha256'])
