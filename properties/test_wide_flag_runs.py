import hashlib
import json
import unittest

from diffuse_copy_public import compare_products, public_values
from recheck import cases, restore_seed
from test_forced_product import PATHS
from test_wide_replay import DIRECTORY, report
from wide_flag_runs import campaign


EXTRA = {'go', 'typescript'}
STEPS = ['below', 'positive', 'negative', 'neighbor', 'cancel']


class WideFlags(unittest.TestCase):
    def test_programs(self):
        distinct = set()
        for seed, suffix in [(1499001, ''), (1499133, '-fresh')]:
            rows, histories, digest = campaign(seed)
            self.assertEqual({r['bits'] for r in rows}, {53, 63, 64, 127, 200})
            for row, history in zip(rows, histories, strict=True):
                self.assertEqual([step for step, _, _ in history], STEPS)
                self.assertEqual(len({result['result']['blob'] for _, _, result in history}), 1)
                m = 1 << row['bits']
                for (step, q, result), target in zip(history, [m-1, m, -m, -m, seed], strict=True):
                    distinct.add(json.dumps(q, sort_keys=True))
                    event, = result['trace']
                    draw, = event['draws']
                    def inner(value):
                        return value[1][1] if row['nested'] else value[row['size']+1]
                    wire = ['integer', str(target)] if abs(target) >= 2**63 else target
                    self.assertEqual(inner(draw), wire)
                    self.assertEqual(event['choice_nodes'][row['size']+1]['value'], row['x'])
                    passing = step in ('neighbor', 'cancel')
                    self.assertEqual(event['verdict'], 'pass' if passing else 'fail')
                    p = public_values(q['program'])
                    self.assertEqual(inner(p['fail_through']), target - int(passing))
                    if step == 'cancel':
                        mapped = p['parts'][1]['parts'][1] if row['nested'] else inner(p['parts'])
                        self.assertGreater(abs(mapped['scale']*row['x']), m)
            for tag in ([suffix] if suffix else ['', '-before', '-control']):
                data = report('wide-flag-runs'+tag)
                self.assertEqual((data['seed'], data['examples'], data['sha256']), (seed, rows, digest))
                self.assertEqual(set(data['workers']), {'rounded', 'narrow'} if tag == '-control' else PATHS | EXTRA)
                for key, groups in data['workers'].items():
                    self.assertEqual(set(groups), set(STEPS))
                    scores = {'lua': [3 if suffix else 4, 2, 2, 2, 0],
                              'cobol': [2, 2, 2, 2, 0], 'c': [10]*5,
                              'rounded': [12, 12, 12, 0, 12], 'narrow': [12, 12, 12, 12, 2]}
                    if tag == '-before':
                        scores.update(go=[0]*5, typescript=[0]*5, kotlin=[4, 2, 4, 4, 0])
                    for step, n in zip(STEPS, scores.get(key, [12]*5), strict=True):
                        expected = {'exact': n} if n else {}
                        if n < 12:
                            expected['replay:event' if tag == '-control' else 'replay:error'] = 12-n
                        self.assertEqual(groups[step]['counts'], expected)
            lua = report('lua-wide-flag-runs'+suffix)
            self.assertEqual(lua['sha256'], digest)
            self.assertEqual(lua['workers'], {'lua': {s: dict(counts={'exact': 12}) for s in STEPS}})
            public = compare_products(campaign, 'wide-flag-runs-public', seed)
            self.assertEqual(public, report('wide-flag-runs-public'+suffix))
            self.assertEqual(public['subsets'], {s: dict(exact=12, total=12) for s in STEPS})
        self.assertEqual(len(distinct), 120)

    def test_replays(self):
        for law in ('forced-product', 'flag-runs', 'flag-errors'):
            for tag in ('', '-fresh', '-before'):
                if law == 'flag-errors' and tag == '-before':
                    continue
                data = report('go-ts-'+law+tag)
                parent = report(law+tag)
                for field in ('examples', 'seed', 'sha256', 'hegeltest', 'libhegel'):
                    self.assertEqual(data[field], parent[field])
                self.assertEqual(set(data['workers']), EXTRA)
                for groups in data['workers'].values():
                    self.assertEqual(set(groups), set(parent['workers']['python']))
                    for step, group in groups.items():
                        expected = parent['workers']['python'][step]['counts']
                        if tag == '-before' and law == 'flag-runs':
                            expected = {'replay:error': 12}
                        self.assertEqual(group['counts'], expected)
        original = report('forced-product-mapped')
        for tag in ('-before', ''):
            data = report('go-ts-mapped-replay'+tag)
            self.assertEqual(data['histories'], original['histories'])
            self.assertEqual(set(data['workers']), EXTRA)
            for groups in data['workers'].values():
                self.assertEqual(set(groups), set(original['workers']['python']))
                for step, group in groups.items():
                    self.assertEqual(group['matched'], 0 if tag and step in ('raised', 'below') else 29)

    def test_generation(self):
        for name, total, paths in [('wide-flag-side', 224, EXTRA | {'kotlin'}),
                                   ('lua-wide-pools', 791, {'lua', 'lua-3b0e18ca'})]:
            data = report(name)
            self.assertEqual(set(data['workers']), paths)
            requests = []
            for filename, source in sorted(data['sources'].items(), key=lambda pair: pair[1]['start']):
                raw = (DIRECTORY/filename).read_bytes()
                self.assertEqual(hashlib.sha256(raw).hexdigest(), source['sha256'])
                self.assertEqual(len(requests), source['start'])
                rows = [restore_seed(q) for _, q in cases(json.loads(raw), None)]
                self.assertEqual(len(rows), source['count'])
                requests.extend(rows)
                for path in paths - {'lua-3b0e18ca'}:
                    self.assertEqual(data['workers'][path][filename],
                                     dict(matched=len(rows), differences=0, errors=0))
            self.assertEqual(len(requests), total)
            self.assertEqual(requests[80], requests[81])
            self.assertEqual(len({json.dumps(q, sort_keys=True) for q in requests}), total-1)
        previous = data['workers']['lua-3b0e18ca']
        self.assertEqual(sum(g['differences'] for g in previous.values()), 28)
        self.assertEqual(previous['landmark-pools.json']['differences'], 17)
        diff = previous['lua-pool-minimum.json']['difference']
        self.assertEqual((diff['call'], diff['rust'], diff['candidate']), (0, 2147483646, 2147483647))
        for name in ('lua-pool-fresh', 'wide-flag-generation'):
            groups = report(name)['batches']
            self.assertEqual(sum(len(g['inputs']) for g in groups), 96)
            for g in groups:
                self.assertEqual((g['findings'], g['failures']), ([], 0))
                self.assertGreater(len({q['budget'] for q in g['inputs']}), 1)

    def test_minima(self):
        from wide_flag_minimum import campaign as minimum
        rows, histories, digest = minimum(0)
        data = report('wide-flag-minimum')
        self.assertEqual((data['examples'], data['sha256']), (rows, digest))
        self.assertEqual({q['blob'] for _, q, _ in histories[0]}, {'AAEAAAAACgEAAAAB'})
        event, error, exact = 'replay:event', 'replay:error', 'exact'
        failures = {'go-before': [event, event, error],
                    'typescript-before': [exact, event, event],
                    'lua-before': [error, exact, error],
                    'kotlin-before': [error, exact, error],
                    'rounded': [exact, event, exact],
                    'narrow': [exact, exact, event]}
        self.assertEqual(set(data['workers']), set(failures) | EXTRA | {'kotlin', 'lua'})
        for path, groups in data['workers'].items():
            for name, category in zip(['overflow', 'neighbor', 'cancel'],
                                      failures.get(path, [exact]*3), strict=True):
                self.assertEqual(groups[name]['counts'], {category: 1})

    def test_positions(self):
        from check_wide_flags import published, validate

        for suffix, result in zip(('', '-fresh'), report('wide-flag-positions'), strict=True):
            batch = published(suffix)
            self.assertEqual((result['seed'], result['sha256']), (batch['seed'], batch['sha256']))
            self.assertEqual(set(result['failures']), set(batch['workers']))
            for path, groups in result['failures'].items():
                validate(batch, path, groups)
                for step, group in batch['workers'][path].items():
                    if 'first' in group:
                        self.assertEqual(min(map(int, groups[step])), group['first']['index'])
