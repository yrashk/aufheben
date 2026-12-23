import hashlib
import json
import unittest

import count_copy_history as copies
import count_total_history as totals
from recheck import cases, restore_seed
from report_matrix import prepare
from test_wide_replay import DIRECTORY, report


class CountHistories(unittest.TestCase):
    def test_generated_histories(self):
        for mod, slug, seeds, count, distinct in [
            (copies, 'count-copy-history', (1482001, 1482167), 6, 138),
            (totals, 'count-total-history', (1482401, 1482537), 8, 75),
        ]:
            requests = set()
            for i, seed in enumerate(seeds):
                rows, histories, digest = mod.campaign(seed)
                self.assertEqual(len(rows), count)
                steps = [name for name, _, _ in histories[0]]
                self.assertEqual(len(set(steps)), 12 if mod is copies else 5)
                for history in histories:
                    self.assertEqual([name for name, _, _ in history], steps)
                    requests.update(json.dumps(req, sort_keys=True) for _, req, _ in history)
                data = report(slug + ('-fresh' if i else ''))
                self.assertEqual((data['seed'], data['examples'], data['sha256']), (seed, rows, digest))
                self.assertEqual(set(data['workers']), {'lua','java','racket','kotlin','python','python-frontend'})
                for groups in data['workers'].values():
                    self.assertEqual(set(groups), set(steps))
                    for group in groups.values():
                        self.assertEqual(group['counts'], {'exact': count})
                if not i or mod is copies:
                    old = report(slug + ('-limits' if i else '-before'))
                    self.assertEqual(old['sha256'], digest)
                    scores = {k:sum(g['counts'].get('exact',0) for g in v.values())
                              for k,v in old['workers'].items()}
                    if mod is totals:
                        self.assertEqual((scores['java'],scores['racket'],scores['lua']), (20,20,32))
                    elif i:
                        self.assertEqual((scores['java'], scores['racket']), (64,64))
                    else:
                        self.assertEqual(scores['kotlin'], 33)
            self.assertEqual(len(requests), distinct)

    def test_copy_controls(self):
        self.assertEqual(copies.transition([2,1,3],[3,1,3,2]), 'grow')
        self.assertEqual(copies.transition([2,0,1],[1,0]), 'trim')
        for changed in ([3,1,3], [3,2,3,2], [4,1,3,2,1], [2,1,3]):
            self.assertIsNone(copies.transition([2,1,3],changed))
        controls = report('count-copy-history-control')
        data = report('count-copy-history')
        self.assertEqual(controls['sha256'], data['sha256'])
        self.assertEqual(set(controls['workers']), {'kotlin-no-copy', 'kotlin-jdk'})
        for name, groups in controls['workers'].items():
            self.assertEqual(set(groups), set(data['workers']['kotlin']))
            for step, group in groups.items():
                expected = {'exact':6}
                if name == 'kotlin-no-copy' and step.endswith(('extended','filtered','sized')):
                    expected = {'generate:.choice_nodes':6}
                    if step == 'grow_filtered':
                        expected = {'generate:.choice_nodes':5, 'exact':1}
                if name == 'kotlin-jdk' and step in ('grow_replay','grow_repair'):
                    expected = {'exact':4, 'replay:envelope':2}
                self.assertEqual(group['counts'], expected)

    def test_confirmation_control(self):
        data = report('count-total-history-control')
        self.assertEqual(data['sha256'], report('count-total-history')['sha256'])
        groups = data['workers']['lua-short']
        self.assertEqual(set(groups), {'scan', 'stop', 'fail', 'replay', 'repair'})
        for step, group in groups.items():
            self.assertEqual(group['counts'], {'unreported:.choice_nodes' if step == 'fail' else 'exact':8})

    def test_kotlin_rechecks(self):
        before, after = [report('kotlin-count-recheck'+s) for s in ('-before','')]
        self.assertEqual(before['sources'], after['sources'])
        distinct = set()
        for name, source in after['sources'].items():
            raw = (DIRECTORY/name).read_bytes()
            self.assertEqual(hashlib.sha256(raw).hexdigest(), source['sha256'])
            distinct.update(json.dumps(restore_seed(req),sort_keys=True)
                            for _,req in cases(json.loads(raw),None))
            row = after['workers']['kotlin'][name]
            errors = 7 if name == 'dependent-schedule.json' else 0
            self.assertEqual((row['matched'],row['errors'],row['differences']), (source['count']-errors,errors,0))
        self.assertEqual(len(distinct), 323)
        for data, score in [(before,187),(after,365)]:
            self.assertEqual(sum(r['matched'] for r in data['workers']['kotlin'].values()),score)
        for suffix in ('-before','','-fresh'):
            data = report('kotlin-dependent-history'+suffix)
            self.assertEqual(data['sha256'], report('dependent-history'+suffix)['sha256'])
            groups = data['workers']['kotlin']
            self.assertEqual(sum(r['counts'].get('exact',0) for r in groups.values()),50 if suffix=='-before' else 70)
        for suffix in ('-before',''):
            edge = report('kotlin-compression'+suffix)
            self.assertEqual(edge['workers']['kotlin']['compression-edge']['error'],40)
        batches = report('kotlin-copy-1482231')['batches']
        self.assertEqual(len(batches),6)
        for b in batches:
            self.assertEqual((b['failures'], len(b['inputs'])), (0,32))
            self.assertGreater(len({req['budget'] for req in b['inputs']}),1)

    def test_unsigned_matrix_seed(self):
        _, examples = prepare([DIRECTORY/'count-schedule.json'])
        self.assertTrue(any(req['seed'] == ['integer',str(2**64-1)] for _,req,_ in examples))
