from copy import deepcopy
import hashlib
import json
import unittest

import list_cap_history
import list_transfer_history
import list_shrink_public
from recheck import cases, restore_seed
from test_wide_replay import DIRECTORY, report


class ListShrinkHistory(unittest.TestCase):
    def check_law(self, name, module, seeds, steps, control, distinct):
        paths = {'kotlin', 'lua', 'racket', 'java', 'python', 'python-frontend'}
        seen = set()
        for seed, suffix in zip(seeds, ['', '-fresh']):
            rows, histories, digest = module.campaign(seed)
            for history in histories:
                self.assertEqual([label for label, _, _ in history], steps)
                seen.update(json.dumps(req, sort_keys=True) for _, req, _ in history)
            for tag in ([suffix] if suffix else ['-before', '', '-control']):
                saved = report('list-'+name+'-history'+tag)
                self.assertEqual((saved['seed'], saved['examples'], saved['sha256']), (seed, rows, digest))
                self.assertEqual(set(saved['workers']), {control} if tag == '-control' else paths)
                for path, groups in saved['workers'].items():
                    self.assertEqual(set(groups), set(steps))
                    for step, g in groups.items():
                        category = 'exact'
                        if step in ('pair','grow','interrupt') and (
                                path == 'lua' or (path == 'kotlin' and tag == '-before')):
                            category = 'worker'
                        if path == 'kotlin-partial' and step == 'grow':
                            category = 'shrink:.choice_nodes'
                        if path == 'kotlin-early' and step == 'interrupt':
                            category = 'shrink:.choice_nodes.length'
                        self.assertEqual(g['counts'], {category: 8})
            public = list_shrink_public.run(name, seed)
            self.assertEqual(public, report('list-'+name+'-public'+suffix))
            self.assertEqual(set(public['subsets']), set(steps))
            for step, group in public['subsets'].items():
                n = 7 if name == 'cap' and step != 'interrupt' else 8
                self.assertEqual(group, dict(exact=n, total=n))
        self.assertEqual(len(seen), distinct)

    def test_cap(self):
        self.check_law('cap', list_cap_history, [1485211, 1485289],
                       ['interrupt', 'complete', 'repair'], 'kotlin-early', 41)

    def test_transfer(self):
        self.check_law('transfer', list_transfer_history, [1485001, 1485127],
                       ['pair','pair_replay','pair_repair','grow','grow_replay','grow_repair'],
                       'kotlin-partial', 88)

    def test_seed_one(self):
        history = list(list_transfer_history.probes(hi=7, threshold=9, ceiling=12,
                                                    maximum=3, seed=1, budget=16))
        for index, expected in [(0, 2), (3, 38)]:
            _, req, run = history[index]
            self.assertEqual(list_transfer_history.start(run['trace']), [[4,6]])
            self.assertEqual(run['result']['draws'], [[2,7]])
            interruptions = [e for e in run['trace'] if e['verdict'] == 'interrupted']
            self.assertEqual(len(interruptions), expected)
            altered = deepcopy(run)
            altered['trace'] = [e for e in altered['trace'] if e['verdict'] != 'interrupted']
            with self.assertRaises(ValueError):
                list_transfer_history.validate(req['program'], altered)
            interruptions[0]['accepted'] = True
            with self.assertRaises(ValueError):
                list_transfer_history.validate(req['program'], run)

    def test_historical(self):
        before = report('kotlin-list-shrink-recheck-before')
        after = report('kotlin-list-shrink-recheck')
        self.assertEqual(before['sources'], after['sources'])
        self.assertEqual(sum(g['errors'] for g in before['workers']['kotlin'].values()), 532)
        seen = set()
        for name, meta in after['sources'].items():
            raw = (DIRECTORY/name).read_bytes()
            self.assertEqual(hashlib.sha256(raw).hexdigest(), meta['sha256'])
            requests = list(cases(json.loads(raw), None))
            self.assertEqual(len(requests), meta['count'])
            seen.update(json.dumps(restore_seed(req), sort_keys=True) for _, req in requests)
            self.assertEqual(after['workers']['kotlin'][name],
                             dict(matched=len(requests), errors=0, differences=0))
        self.assertEqual(len(seen), 573)
        self.assertEqual(sum(s['count'] for s in after['sources'].values()), 653)

    def test_reductions(self):
        intermediate = report('kotlin-list-shrink-recheck-intermediate')
        self.assertEqual(intermediate['sources'], report('kotlin-list-shrink-recheck')['sources'])
        self.assertEqual(sum(g['differences'] for g in intermediate['workers']['kotlin'].values()), 137)
        name = 'kotlin-list-shrink-1485187-intermediate.json'
        raw = (DIRECTORY/name).read_bytes()
        original = json.loads(raw)['batches']
        findings = [f for b in original for f in b['findings']]
        self.assertEqual(sum(f['occurrences'] for f in findings), 14)
        self.assertEqual(len(findings), 4)
        for f in findings:
            self.assertEqual(f['difference']['category'], 'shrink:.choice_nodes.length')
        regression = list_cap_history.draw_run(3, 2, 0, 6018027440425668119, 8, 3)
        self.assertEqual(findings[0]['reduced'], dict(program=regression[0], seed=6018027440425668119, budget=8))
        self.assertEqual([n['value'] for n in regression[2]['choice_nodes']], [True, 1, True, 0])
        replay = report('kotlin-list-shrink-reductions')
        self.assertEqual(replay['sources'][name]['sha256'], hashlib.sha256(raw).hexdigest())
        self.assertEqual(replay['workers']['kotlin'][name], dict(differences=0, errors=0, matched=196))
        for seed in (1485187, 1485397):
            data = report(f'kotlin-list-shrink-{seed}')
            self.assertEqual(data['seed'], seed)
            self.assertEqual(len({b['family'] for b in data['batches']}), 12)
            for old, new in zip(original, data['batches'], strict=True):
                self.assertEqual(old['family'], new['family'])
                if seed == 1485187:
                    self.assertEqual(old['inputs'], new['inputs'])
                self.assertEqual((len(new['inputs']), new['failures'], new['findings']), (16, 0, []))
                self.assertGreater(len({r['budget'] for r in new['inputs']}), 1)
