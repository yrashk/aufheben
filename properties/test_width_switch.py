"""Pin sampler dispatch separately from byte extraction and mixed tape replay."""
import hashlib
import json
import os
import unittest

from affine_history import measure
from diffuse_copy_public import compare_products
from recheck import cases, restore_seed
from test_masked_distance import PATHS
from test_wide_replay import DIRECTORY, report
from width_switch import campaign


class WidthSwitch(unittest.TestCase):
    def test_histories(self):
        unique = set()
        steps = ['touch', 'cross', 'replay', 'repair', 'far']
        for seed, suffix in [(1512101,''), (1512257,'-fresh')]:
            rows, histories, digest = campaign(seed)
            self.assertEqual({(r['sign'], r['width']) for r in rows},
                             {(s,w) for s in (-1,1) for w in (31,255,256,257,4097,65537)})
            self.assertEqual({r['nested'] for r in rows}, {True,False})
            for history in histories:
                self.assertEqual([s for s, *_ in history], steps)
                unique.update(json.dumps(q, sort_keys=True) for _,q,_ in history)
                self.assertEqual(history[2][1]['blob'], history[3][1]['blob'])
            public = compare_products(campaign,'width-switch-public',seed)
            self.assertEqual(public, report('width-switch-public'+suffix))
            self.assertEqual(public['subsets'], {s:dict(exact=12,total=12) for s in steps})
            for stage in ('-before',''):
                data = report('width-switch'+stage+suffix)
                self.assertEqual((data['seed'],data['examples'],data['sha256']), (seed,rows,digest))
                self.assertEqual(set(data['workers']), PATHS)
                for path,groups in data['workers'].items():
                    self.assertEqual(set(groups),set(steps))
                    for name,group in groups.items():
                        missing = (path in ('lua','cobol') or (stage and path=='kotlin') or
                                   (path in ('ada','pascal','fortran') and name!='touch'))
                        category = 'replay:error' if name in ('replay','repair') else 'worker'
                        self.assertEqual(group['counts'], {category if missing else 'exact':12})
            if cmd := os.getenv('KOTLIN_WORKER'):
                self.assertEqual(measure(cmd,histories),data['workers']['kotlin'])
            if not suffix:
                controls = report('width-switch-control')
                self.assertEqual(controls['sha256'], digest)
                for mutant,affected in [('dispatch',{'touch'}),('byte',{'cross','far'})]:
                    for name in steps:
                        counts = controls['workers'][mutant][name]['counts']
                        self.assertEqual(counts, {'generate:.choice_nodes' if name in affected else 'exact':12})
        self.assertEqual(len(unique),120)

    def test_retained(self):
        for slug,count in [('giant-copy',96),('giant-translation',132),
                           ('giant-copy-edge',21),('giant-boundary',24)]:
            for suffix in (['','-fresh'] if count>24 else ['']):
                old = report(slug+suffix)
                new = report('kotlin-'+slug+suffix)
                for key in ('examples','seed','sha256','hegeltest','libhegel'):
                    self.assertEqual(new[key],old[key])
                groups = new['workers']['kotlin']
                self.assertEqual(groups.keys(),old['workers']['kotlin'].keys())
                self.assertEqual(sum(g['counts']['exact'] for g in groups.values()),count)
                for name,g in groups.items():
                    self.assertEqual(g['counts'],{'exact':sum(old['workers']['kotlin'][name]['counts'].values())})

    def test_streams(self):
        same,replay = report('width-switch-same'),report('width-switch-replay')
        inputs = set()
        sources = {'width-switch-streams.json':160,'giant-copy-streams.json':160,'giant-fresh.json':240}
        self.assertEqual(set(same['sources']),set(sources))
        self.assertEqual(set(replay['sources']),set(sources))
        for name,count in sources.items():
            payload = (DIRECTORY/name).read_bytes()
            digest = hashlib.sha256(payload).hexdigest()
            self.assertEqual(same['sources'][name]['sha256'],digest)
            self.assertEqual(same['sources'][name]['count'],count)
            self.assertEqual(replay['sources'][name],digest)
            data = json.loads(payload)
            if name.startswith('width-switch'):
                self.assertEqual(data['seed'],1512423)
                for batch in data['batches']:
                    self.assertEqual((batch['failures'],len(batch['inputs'])),(0,32))
                    self.assertGreater(len({q['budget'] for q in batch['inputs']}),1)
            inputs.update(json.dumps(restore_seed(q),sort_keys=True) for _,q in cases(data,None))
            self.assertEqual(same['workers']['kotlin'][name],dict(errors=0,differences=0,matched=count))
        self.assertEqual(len(inputs),559)
        self.assertTrue(replay['exact_blob'])
        self.assertEqual(replay['workers'],dict(kotlin=dict(changed=338,replays=338,skipped=222)))
