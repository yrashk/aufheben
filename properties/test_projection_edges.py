import json
import unittest

from check_wide_flags import published, validate
from diffuse_copy_public import compare_products, public_values
from projection_edges import campaign
from projection_minimum import campaign as minimum
from test_forced_product import PATHS
from test_wide_replay import report


STEPS = ['zero', 'borrow', 'plain', 'tag', 'cross', 'carry']
WORKERS = PATHS | {'go', 'typescript'}


class ProjectionEdges(unittest.TestCase):
    def test_edges(self):
        unique = set()
        for seed, suffix in [(1500011, ''), (1500187, '-fresh')]:
            rows, histories, digest = campaign(seed)
            self.assertEqual({r['nested'] for r in rows}, {True, False})
            self.assertEqual({r['scale'] < 0 for r in rows}, {True, False})
            for row, history in zip(rows, histories, strict=True):
                x, size = row['x'], row['size']
                magnitude = 1 << (abs(row['scale']).bit_length()-1)
                self.assertEqual([name for name, *_ in history], STEPS)
                self.assertEqual(len({r['result']['blob'] for _, _, r in history}), 1)
                self.assertEqual(len({q['blob'] for _, q, _ in history}), 2)
                targets = [0, -1, 2**63-1, -2**63, 2**63, -magnitude]
                for (step, q, expected), target in zip(history, targets, strict=True):
                    unique.add(json.dumps(q, sort_keys=True))
                    event, = expected['trace']
                    nodes = event['choice_nodes']
                    self.assertEqual([n['was_forced'] for n in nodes],
                                     [True]*size + [False]*2 + [True]*size)
                    self.assertEqual(nodes[size+1]['value'], x)
                    def inner(v):
                        return v[1][1] if row['nested'] else v[size+1]
                    wire = ['integer', str(target)] if abs(target) >= 2**63 else target
                    self.assertEqual(inner(event['draws'][0]), wire)
                    changed = step in ('borrow', 'cross')
                    self.assertEqual(event['verdict'], 'pass' if changed else 'fail')
                    bound = public_values(q['program']['fail_through'])
                    self.assertEqual(inner(bound), target-int(changed))
            for tag in ([suffix] if suffix else ['', '-before', '-control']):
                data = report('projection-edges'+tag)
                self.assertEqual((data['examples'], data['sha256'], data['seed']), (rows, digest, seed))
                control = tag == '-control'
                self.assertEqual(set(data['workers']), {'truncated', 'untagged'} if control else WORKERS)
                for key, groups in data['workers'].items():
                    self.assertEqual(set(groups), set(STEPS))
                    scores = {'truncated': [12, 0, 3, 0, 3, 0], 'untagged': [12, 12, 12, 0, 0, 12]}
                    if tag == '-before':
                        scores.update(c=[0]*6, cobol=[0]*6)
                    for step, n in zip(STEPS, scores.get(key, [12]*6), strict=True):
                        counts = {'exact': n} if n else {}
                        if n < 12:
                            counts['replay:event' if control else 'replay:error'] = 12-n
                        self.assertEqual(groups[step]['counts'], counts)
            public = compare_products(campaign, 'projection-edges-public', seed)
            self.assertEqual(public, report('projection-edges-public'+suffix))
            self.assertEqual(public['subsets'], {s: dict(exact=12, total=12) for s in STEPS})
        self.assertEqual(len(unique), 144)

    def test_reduction(self):
        rows, histories, digest = minimum(0)
        data = report('projection-minimum')
        self.assertEqual((data['examples'], data['sha256']), (rows, digest))
        self.assertEqual({q['blob'] for _, q, _ in histories[0]}, {'AAEAAAAACgEAAAAB'})
        self.assertEqual(set(data['workers']), {'c', 'cobol', 'c-before', 'cobol-before'})
        for key, groups in data['workers'].items():
            self.assertEqual(set(groups), {'decimal', 'binary', 'positive', 'negative'})
            for step, group in groups.items():
                error = key.endswith('-before') and (key, step) != ('c-before', 'decimal')
                self.assertEqual(group['counts'], {'replay:error' if error else 'exact': 1})

    def test_preserved_positions(self):
        for suffix, old in zip(('', '-fresh'), report('wide-flag-positions-before'), strict=True):
            previous = published(suffix, historical=True)
            self.assertEqual(old['sha256'], previous['sha256'])
            self.assertEqual(set(old['failures']), WORKERS)
            for key, failures in old['failures'].items():
                validate(previous, key, failures)
            for groups in published(suffix)['workers'].values():
                self.assertTrue(all(g['counts'] == {'exact': 12} for g in groups.values()))

    def test_release(self):
        from projection_generation import campaign as generate

        for seed, total in [(1500011, 148), (1500187, 140)]:
            rows, histories, digest = generate(seed)
            batch = report(f'projection-release-{seed}')
            self.assertEqual((batch['examples'], batch['sha256'], batch['seed']), (rows, digest, seed))
            self.assertGreater(len({r['budget'] for r in rows}), 4)
            self.assertEqual(sum(len(h[0][2]['trace']) for h in histories), total)
            public = compare_products(generate, 'projection-release-public', seed)
            suffix = '' if seed == 1500011 else '-fresh'
            self.assertEqual(public, report('projection-release-public'+suffix))
            self.assertEqual(public['subsets'], {'release': dict(exact=12, total=12)})
            self.assertEqual(set(batch['workers']), WORKERS)
            for groups in batch['workers'].values():
                self.assertEqual(groups, {'release': dict(counts={'exact': 12})})

    def test_generation_limits(self):
        import hashlib
        from recheck import cases, restore_seed
        from test_wide_replay import DIRECTORY

        data = report('projection-side')
        self.assertEqual(set(data['workers']), {'c', 'cobol'})
        inputs, unsupported = set(), set()
        for filename, src in data['sources'].items():
            raw = (DIRECTORY/filename).read_bytes()
            self.assertEqual(hashlib.sha256(raw).hexdigest(), src['sha256'])
            qs = [restore_seed(q) for _, q in cases(json.loads(raw), None)]
            self.assertEqual(len(qs), src['count'])
            errors = []
            for i, q in enumerate(qs):
                key = json.dumps(q, sort_keys=True)
                inputs.add(key)
                p = q['program']
                if p['kind'] == 'integer' and (p['lo'] < -32768 or p['hi'] > 65535):
                    unsupported.add(key)
                    errors.append(i+src['start'])
            self.assertEqual(data['workers']['c'][filename], dict(matched=len(qs), differences=0, errors=0))
            expected = dict(matched=len(qs)-len(errors), differences=0, errors=len(errors))
            if errors:
                expected['error'] = dict(index=errors[0], message='unsupported scalar request')
            self.assertEqual(data['workers']['cobol'][filename], expected)
        self.assertEqual((len(inputs), len(unsupported)), (319, 58))
