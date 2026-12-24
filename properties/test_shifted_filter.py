import json
import unittest

from filtered_precision_public import run
from mixed_campaign import payload
from pair_replay import body
from shifted_filter import campaign
from shifted_limits import campaign as limits
from test_projection_edges import WORKERS
from test_wide_replay import report


STEPS = ('base', 'positive_short', 'positive', 'positive_replay', 'positive_repair',
         'negative_short', 'negative', 'negative_replay', 'negative_repair')


class ShiftedFilter(unittest.TestCase):
    def test_signed_programs(self):
        requests = set()
        for suffix, seed in [('', 1501001), ('-fresh', 1501187)]:
            rows, histories, digest = campaign(seed)
            self.assertEqual({r['program']['hi']-r['program']['lo'] for r in rows},
                             {31, 127, 255, 256, 257, 4095})
            self.assertGreater(len({r['budget'] for r in rows}), 2)
            for i, (row, history) in enumerate(zip(rows, histories, strict=True)):
                center = (-1, 1)[i%2] * 2**(16, 31, 52, 53, 55, 62)[i//2]
                self.assertTrue(row['program']['lo'] < center < row['program']['hi'])
                self.assertEqual(tuple(n for n, *_ in history), STEPS)
                for name, q, result in history:
                    requests.add(json.dumps(q, sort_keys=True))
                    if name.endswith('_short'):
                        self.assertEqual(result['result'], {'status': 'pass'})
                        continue
                    event = result['trace'][-1]
                    raw = event['choice_nodes'][0]['value']
                    self.assertEqual(payload(result['result']['blob']), body([raw]))
                    self.assertEqual(event['verdict'], 'pass' if name.endswith('_repair') else 'fail')
                    if 'op' in q:
                        self.assertEqual(q['blob'], result['result']['blob'])
            for tag in ([suffix] if suffix else ['', '-before', '-control']):
                batch = report('shifted-filter'+tag)
                self.assertEqual((batch['examples'], batch['seed'], batch['sha256']), (rows, seed, digest))
                expected = {'extra', 'truncated'} if tag == '-control' else WORKERS
                self.assertEqual(set(batch['workers']), expected)
                for key, groups in batch['workers'].items():
                    self.assertEqual(set(groups), set(STEPS))
                    for name, group in groups.items():
                        replay = name.endswith(('_replay', '_repair'))
                        counts = {'exact': 12}
                        if key == 'cobol' and tag == '-before':
                            counts = {'exact': 10, 'replay:error': 2} if replay else {'worker': 12}
                        elif key == 'extra' and not replay:
                            counts = {'exact': 4, 'generate:.choice_nodes': 8}
                        elif key == 'truncated' and not replay and not name.endswith('_short'):
                            counts = {'result.blob': 12}
                        self.assertEqual(group['counts'], counts)
            public = run(seed, shifted=True)
            self.assertEqual(public, report('shifted-filter-public'+suffix))
            self.assertEqual(public['subsets'], {s: dict(exact=12, total=12) for s in STEPS})
        self.assertEqual(len(requests), 216)

    def test_signed_limits(self):
        rows, histories, digest = limits(0)
        batch = report('shifted-limits')
        self.assertEqual((batch['examples'], batch['sha256']), (rows, digest))
        self.assertEqual(set(batch['workers']), {'cobol', 'cobol-before', 'extra', 'truncated'})
        self.assertEqual(len(histories[0]), 21)
        for key, groups in batch['workers'].items():
            self.assertEqual(set(groups), {n for n, *_ in histories[0]})
            for name, group in groups.items():
                category = 'exact'
                replay = name.endswith(('_replay', '_repair'))
                if key == 'cobol-before':
                    if not replay:
                        category = 'worker'
                    elif name.startswith('affine'):
                        category = 'replay:error'
                if key == 'extra' and name in ('minimum', 'maximum', 'rank'):
                    category = 'generate:.choice_nodes'
                if key == 'truncated' and not replay:
                    category = 'result.blob'
                self.assertEqual(group['counts'], {category: 1})

    def test_conversion(self):
        import hashlib
        from collections import Counter
        from signed_conversion import campaign as conversion
        from test_wide_replay import DIRECTORY

        rows, histories, digest = conversion(6)
        data = report('signed-conversion')
        self.assertEqual((data['examples'], data['sha256']), (rows, digest))
        old = dict(generate='generate:.verdict', shrink='shrink:.accepted',
                   reject='shrink:.verdict', idle='shrink:.verdict', residue='shrink:.verdict')
        self.assertEqual(set(data['workers']), {'before', 'cobol'})
        for key, groups in data['workers'].items():
            self.assertEqual(set(groups), {n for n, *_ in histories[0]})
            self.assertEqual(len(groups), 11)
            for name, group in groups.items():
                category = old.get(name, 'exact') if key == 'before' else 'exact'
                self.assertEqual(group['counts'], {category: 1})

        positions = report('signed-conversion-positions')
        raw = (DIRECTORY/positions['source']).read_bytes()
        self.assertEqual(hashlib.sha256(raw).hexdigest(), positions['sha256'])
        current = json.loads(raw)
        self.assertEqual(current['seed'], 1501351)
        counts = Counter()
        self.assertEqual(positions['current'], {'shifted-divisible': {}, 'int32-window': {}})
        for batch in current['batches']:
            self.assertEqual((batch['failures'], batch['findings']), (0, []))
            self.assertEqual(len(batch['inputs']), 48)
            self.assertGreater(len({q['budget'] for q in batch['inputs']}), 1)
            for index, diff in positions['before'][batch['family']].items():
                self.assertTrue(0 <= int(index) < 48)
                self.assertEqual(diff['candidate_draws'], [-2**31])
                self.assertEqual(diff['rust_draws'], diff['candidate_draws'])
                self.assertEqual(diff['candidate'], 'pass')
                counts[diff['category'], diff['rust']] += 1
        self.assertEqual(counts, {('generate:.verdict', 'fail'): 13,
                                  ('shrink:.verdict', 'fail'): 3, ('shrink:.verdict', 'reject'): 1})
        replay = report('shifted-generation-replay')
        self.assertTrue(replay['exact_blob'])
        self.assertEqual(replay['workers'], {'cobol': dict(changed=133, replays=133, skipped=155)})
        for name, digest in replay['sources'].items():
            self.assertEqual(hashlib.sha256((DIRECTORY/name).read_bytes()).hexdigest(), digest)

    def test_tail(self):
        from diffuse_copy_public import compare_products
        from shifted_tail import campaign as tail
        positions = report('shifted-tail-positions-before')
        self.assertEqual(report('shifted-tail-positions'), dict(positions, kotlin={}))
        self.assertEqual(set(positions), {'cobol', 'kotlin'})
        self.assertEqual(set(positions['cobol']['historical']), {'50', '85'})
        self.assertNotIn('historical', positions['kotlin'])
        unique = set()
        for seed, suffix in [(1501471, ''), (1501633, '-fresh')]:
            data = report('shifted-tail'+suffix)
            rows, histories, digest = tail(seed)
            self.assertEqual((data['seed'], data['sha256'], data['examples']), (seed, digest, rows))
            self.assertEqual(set(data['workers']), WORKERS)
            for history in histories:
                unique.update(json.dumps(q, sort_keys=True) for _, q, _ in history)
            steps = [s for s, *_ in histories[0]]
            for key, groups in data['workers'].items():
                errors = positions.get(key, {}).get(str(seed), {})
                self.assertEqual(set(groups), set(steps))
                for step, group in groups.items():
                    misses = errors.get(step, {})
                    expected = 0
                    if key == 'cobol' and step.endswith('_long'):
                        expected = 12 if suffix else (8 if step == 'positive_long' else 7)
                    if key == 'kotlin' and suffix and step == 'negative_long':
                        expected = 1
                    self.assertEqual(len(misses), expected)
                    counts = {'exact': 12-expected} if expected < 12 else {}
                    if misses:
                        counts['generate:.choice_nodes'] = expected
                        first = min(misses, key=int)
                        self.assertEqual(group['first'], dict(index=int(first), difference=misses[first]))
                        for index, diff in misses.items():
                            event = histories[int(index)][steps.index(step)][2]['trace'][diff['call']]
                            self.assertEqual(diff['rust_draws'], event['draws'])
                            self.assertNotEqual(diff['candidate_draws'], event['draws'])
                    self.assertEqual(group['counts'], counts)
            updated = report('kotlin-shifted-tail'+suffix)
            self.assertEqual((updated['examples'], updated['sha256'], updated['seed']), (rows, digest, seed))
            self.assertEqual(updated['workers'], {'kotlin': {s: dict(counts={'exact': 12}) for s in steps}})
            public = compare_products(tail, 'shifted-tail-public', seed)
            self.assertEqual(public, report('shifted-tail-public'+suffix))
            self.assertEqual(public['subsets'], {s: dict(exact=12, total=12) for s in steps})
        self.assertEqual(len(unique), 92)

    def test_archives(self):
        import hashlib
        from recheck import cases, restore_seed
        from test_wide_replay import DIRECTORY
        unique = set()
        for suffix, total in [('side', 499), ('history', 629)]:
            data = report('shifted-generation-'+suffix)
            start = len(unique)
            for filename, src in data['sources'].items():
                raw = (DIRECTORY/filename).read_bytes()
                self.assertEqual(hashlib.sha256(raw).hexdigest(), src['sha256'])
                qs = [restore_seed(q) for _, q in cases(json.loads(raw), None)]
                self.assertEqual(len(qs), src['count'])
                unique.update(json.dumps(q, sort_keys=True) for q in qs)
                score = data['workers']['cobol'][filename]
                misses = 2 if filename == 'shifted-window.json' else 0
                self.assertEqual((score['matched'], score['differences'], score['errors']),
                                 (len(qs)-misses, misses, 0))
            self.assertEqual(len(unique)-start, total)

    def test_exponents(self):
        import hashlib
        from tail_sweep import campaign as sweep
        from test_wide_replay import DIRECTORY

        positions = report('tail-sweep-positions')
        self.assertEqual(set(positions), {'cobol', 'kotlin-before', 'kotlin'})
        self.assertEqual(positions['kotlin'], {})
        unique = set()
        for seed, scores in [
                (1501777, {'cobol': [74, 78], 'kotlin-before': [123, 121]}),
                (1501973, {'cobol': [85, 87], 'kotlin-before': [122, 120]})]:
            data = report('tail-sweep-'+str(seed))
            rows, histories, digest = sweep(seed)
            self.assertEqual((data['examples'], data['sha256'], data['seed']), (rows, digest, seed))
            self.assertEqual({r['bits'] for r in rows}, set(range(32, 53)))
            self.assertEqual(set(data['workers']), WORKERS | {'kotlin-before'})
            unique.update(json.dumps(q, sort_keys=True) for h in histories for _, q, _ in h)
            for key, groups in data['workers'].items():
                self.assertEqual(set(groups), {'positive', 'negative'})
                for j, name in enumerate(('positive', 'negative')):
                    n = scores.get(key, [126, 126])[j]
                    misses = positions.get(key, {}).get(str(seed), {}).get(name, {})
                    self.assertEqual(len(misses), 126-n)
                    expected = {'exact': n}
                    if misses:
                        expected['generate:.choice_nodes'] = len(misses)
                    self.assertEqual(groups[name]['counts'], expected)
                    for index, diff in misses.items():
                        event = histories[int(index)][j][2]['trace'][diff['call']]
                        self.assertEqual(event['draws'], diff['rust_draws'])
                        self.assertNotEqual(event['draws'], diff['candidate_draws'])
        self.assertEqual(len(unique), 502)
        archive = report('kotlin-tail-history')
        self.assertEqual(set(archive['workers']), {'kotlin', 'before'})
        self.assertEqual(sum(s['count'] for s in archive['sources'].values()), 1143)
        for filename, source in archive['sources'].items():
            self.assertEqual(hashlib.sha256((DIRECTORY/filename).read_bytes()).hexdigest(), source['sha256'])
            for groups in archive['workers'].values():
                self.assertEqual(groups[filename], dict(matched=source['count'], errors=0, differences=0))
