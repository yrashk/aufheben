import hashlib
import json
import unittest

from diffuse_copy_public import compare_products
from flag_runs import campaign
from test_forced_product import PATHS, STEPS
from test_wide_replay import report


class FlagRuns(unittest.TestCase):
    def test_programs(self):
        names = ['replace', 'append', 'inside', 'prefix', 'longer']
        distinct = set()
        for seed, suffix in [(1498001, ''), (1498133, '-fresh')]:
            rows, histories, digest = campaign(seed)
            self.assertEqual(len(rows), 12)
            for field, values in [('p', {.25, .5, .75}), ('scale', {-7, 0, 3}),
                                  ('nested', {False, True}), ('flag', {False, True})]:
                self.assertEqual({r[field] for r in rows}, values)
            for row, history in zip(rows, histories, strict=True):
                self.assertEqual([k for k, _, _ in history], names)
                self.assertEqual(history[0][2], history[1][2])
                self.assertNotEqual(history[0][1]['blob'], history[1][1]['blob'])
                n = row['size']
                for name, q, outcome in history:
                    distinct.add(json.dumps(q, sort_keys=True))
                    event, = outcome['trace']
                    self.assertEqual(event['verdict'], 'fail' if name in names[:2] else 'pass')
                    nodes = event['choice_nodes']
                    self.assertEqual([node['was_forced'] for node in nodes],
                                     [True]*n + [False, False] + [True]*n)
                    self.assertIs(nodes[n]['value'], row['flag'])
                    self.assertEqual(nodes[n+1]['value'], row['x'])
            for tag in ([suffix] if suffix else ['', '-before', '-control', '-initial', '-escape']):
                data = report('flag-runs'+tag)
                old = tag in ('-initial', '-escape')
                controls = tag in ('-control', '-escape')
                expected = digest
                if old:
                    earlier = [h[:-1] for h in histories]
                    expected = hashlib.sha256(json.dumps(earlier, sort_keys=True).encode()).hexdigest()
                self.assertEqual((data['seed'], data['examples'], data['sha256']), (seed, rows, expected))
                self.assertEqual(set(data['workers']), {'short', 'prefix'} if controls else PATHS)
                for path, groups in data['workers'].items():
                    self.assertEqual(set(groups), set(names[:-1] if old else names))
                    for name, group in groups.items():
                        category = 'exact'
                        if path == 'cobol' and tag in ('-initial', '-before'):
                            category = 'replay:error'
                        if path == 'short' and name in ('append', 'inside'):
                            category = 'replay:error'
                        if path == 'prefix' and name == 'longer':
                            category = 'replay:event'
                            self.assertEqual(group['first']['difference']['field'], '.verdict')
                        self.assertEqual(group['counts'], {category: 12})
            public = compare_products(campaign, 'flag-runs-public', seed)
            self.assertEqual(public, report('flag-runs-public'+suffix))
            self.assertEqual(public['subsets'], {name: dict(exact=12, total=12) for name in names})
        self.assertEqual(len(distinct), 120)

    def test_rechecks(self):
        for suffix in ('', '-fresh'):
            data = report('cobol-forced-product'+suffix)
            previous = report('forced-product'+suffix)
            for field in ('seed', 'examples', 'sha256', 'hegeltest', 'libhegel'):
                self.assertEqual(data[field], previous[field])
            self.assertEqual(data['workers'], {'cobol': {s: dict(counts={'exact': 10}) for s in STEPS}})
        for name, source, field in [('forced-product-mapped', 'forced-product-mapped', 'histories'),
                                    ('flag-side', 'forced-side', 'sources')]:
            data = report('cobol-'+name)
            earlier = report(source)
            self.assertEqual(data[field], earlier[field])
            self.assertEqual(data['workers'], {'cobol': earlier['workers']['python']})
        fresh = report('cobol-flag-1498277')
        self.assertEqual(fresh['seed'], 1498277)
        self.assertEqual([g['family'] for g in fresh['batches']], ['tuple-copies', 'affine-copies'])
        for group in fresh['batches']:
            self.assertEqual((len(group['inputs']), group['failures'], group['findings']), (32, 0, []))
            self.assertGreater(len({q['budget'] for q in group['inputs']}), 1)

    def test_edited_recordings(self):
        from flag_errors import examples, digest_cases

        names = {'missing-bit', 'missing-int', 'integer-as-bit', 'bit-as-int'}
        requests = set()
        for suffix, seed in [('', 1498001), ('-fresh', 1498133)]:
            rows, parent, cases = examples(seed)
            self.assertEqual(parent, report('flag-runs'+suffix)['sha256'])
            for q, _, edits in cases:
                self.assertEqual({name for name, _ in edits}, names)
                for _, edited in edits:
                    self.assertNotEqual(q['blob'], edited['blob'])
                    requests.add(json.dumps(edited, sort_keys=True))
            for tag in ([suffix] if suffix else ['', '-control']):
                batch = report('flag-errors'+tag)
                self.assertEqual((batch['seed'], batch['parent_sha256'], batch['examples'], batch['sha256']),
                                 (seed, parent, rows, digest_cases(cases)))
                self.assertEqual(set(batch['workers']), {'unsupported', 'loose'} if tag == '-control' else PATHS)
                for path, groups in batch['workers'].items():
                    self.assertEqual(set(groups), names)
                    for name, group in groups.items():
                        expected = 'control' if path == 'unsupported' else 'refused'
                        if (path, name) == ('loose', 'integer-as-bit'):
                            expected = 'accepted'
                        self.assertEqual(group['counts'], {expected: 12})
        self.assertEqual(len(requests), 96)
