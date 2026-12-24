"""Rebuild the projected assumption histories and check independent scores."""
import hashlib
import json
import os
import unittest

from affine_history import measure
from cancel_boundary import campaign as boundary
from cancel_filter import campaign as cancellation
from filtered_precision_public import run
from projected_health import campaign
from recheck import cases, restore_seed
from test_wide_replay import DIRECTORY, report


class ProjectedHealth(unittest.TestCase):
    def test_filter(self):
        requests = set()
        for seed, tag in [(1504301,''), (1504417,'-fresh')]:
            rows, histories, digest = campaign(seed)
            names = {'open','replay','repair','odd_strict','odd_empty','residue_strict','residue_empty'}
            self.assertEqual(len(rows), 4)
            for history in histories:
                self.assertEqual({n for n, *_ in history}, names)
                requests.update(json.dumps(q, sort_keys=True) for _,q,_ in history)
            public = run(seed, health=True)
            self.assertEqual(public, report('projected-health-public'+tag))
            self.assertEqual(public['subsets'], {n:dict(exact=4,total=4) for n in names})
            for suffix in ([tag] if tag else ['', '-before', '-control']):
                batch = report('projected-health'+suffix)
                self.assertEqual((batch['seed'], batch['sha256'], batch['examples']), (seed, digest, rows))
                keys = {'ada','pascal','fortran','c','python','python-frontend','cpp','cpp-adapted'}
                if suffix == '-control':
                    keys = {'parity','divisor','suppression'}
                self.assertEqual(set(batch['workers']), keys)
                for key, groups in batch['workers'].items():
                    self.assertEqual(set(groups), names)
                    for name, score in groups.items():
                        category = 'exact'
                        if key == 'fortran' or (key == 'pascal' and suffix == '-before'):
                            category = 'replay:error' if name in ('replay','repair') else 'worker'
                        if ((key == 'parity' and name.startswith('odd_')) or
                                (key == 'divisor' and name.startswith('residue_'))):
                            category = 'generate:.verdict'
                        if key == 'suppression' and name.endswith('_empty'):
                            category = 'length:candidate:filter_too_much'
                        self.assertEqual(score['counts'], {category:4}, (key,name))
                        if category != 'exact':
                            self.assertEqual(score['first']['difference']['category'], category)
                    if suffix == tag and (command := os.getenv('PROJECTED_'+key.upper().replace('-', '_'))):
                        self.assertEqual(measure(command, histories), groups)
        self.assertEqual(len(requests), 56)

    def test_old_cancellations(self):
        for slug, generate, seed in [('cancel-boundary',boundary,0), ('cancel-filter',cancellation,1503601),
                                     ('cancel-filter-fresh',cancellation,1503757)]:
            rows, histories, digest = generate(seed)
            batch = report('pascal-'+slug)
            self.assertEqual((batch['seed'], batch['sha256'], batch['examples']), (seed,digest,rows))
            self.assertEqual(digest, report(slug)['sha256'])
            scores = {n:dict(counts=dict(exact=len(rows))) for n, *_ in histories[0]}
            self.assertEqual(batch['workers'], {'pascal':scores})
            if command := os.getenv('PROJECTED_PASCAL'):
                self.assertEqual(measure(command, histories), batch['workers']['pascal'])

    def test_history(self):
        data = report('pascal-decimal-history')
        inputs = []
        for filename, source in data['sources'].items():
            payload = (DIRECTORY/filename).read_bytes()
            self.assertEqual(source['sha256'], hashlib.sha256(payload).hexdigest())
            rows = [json.dumps(restore_seed(q), sort_keys=True) for _,q in cases(json.loads(payload),None)]
            inputs.extend(rows)
            self.assertEqual(source['count'], len(rows))
            self.assertEqual(data['workers']['pascal'][filename], dict(errors=0,differences=0,matched=len(rows)))
        self.assertEqual((len(inputs),len(set(inputs))), (1251,1234))
        fresh = report('pascal-decimal-fresh')
        self.assertEqual(fresh['seed'], 1504529)
        self.assertEqual(len({json.dumps(restore_seed(q),sort_keys=True) for _,q in cases(fresh,None)}), 128)
        for batch in fresh['batches']:
            self.assertEqual((batch['failures'],len(batch['inputs'])), (0,32))
            self.assertGreater(len({q['budget'] for q in batch['inputs']}), 1)
        replay = report('pascal-decimal-replay')
        self.assertTrue(replay['exact_blob'])
        self.assertEqual(replay['workers'], {'pascal':dict(changed=93,replays=93,skipped=35)})
        name = 'pascal-decimal-fresh.json'
        self.assertEqual(replay['sources'], {name:hashlib.sha256((DIRECTORY/name).read_bytes()).hexdigest()})
