import hashlib
import json
import unittest

from diffuse_copy_public import run
from forced_product import campaign, canonical, integer, product, ref
from recheck import cases, restore_seed
from test_wide_replay import DIRECTORY, report


PATHS = {'c', 'cobol', 'lua', 'racket', 'java', 'kotlin', 'python', 'python-frontend'}
STEPS = 'original swap retype cut extend exact repair longer'.split()


class ForcedProduct(unittest.TestCase):
    def test_minimum(self):
        yes = dict(kind='weighted', p=1.0)
        ordinary = integer(1, 9)
        for tape, parts, expected in [
                ([False], [yes], [True]),
                ([5, 6], [yes, ordinary], [True, 6]),
                ([5], [ordinary, dict(yes, p=0.0)], [5, False])]:
            result = ref.record(product(*parts), 0, canonical(tape), fail_always=True)['result']
            self.assertEqual(result['draws'], [tuple(expected)])
            self.assertEqual(canonical(expected), canonical(result['draws'][0]))
        with self.assertRaises(ref.h.DidNotReproduce):
            ref.record(product(yes, ordinary), 0, canonical([5]), fail_always=True)

    def test_histories(self):
        requests = set()
        for seed, suffix in [(1497001, ''), (1497133, '-fresh')]:
            rows, histories, digest = campaign(seed)
            for history in histories:
                self.assertEqual([name for name, _, _ in history], STEPS)
                requests.update(json.dumps(q, sort_keys=True) for _, q, _ in history)
                results = {name: r for name, _, r in history}
                self.assertEqual(results['swap'], results['retype'])
                self.assertEqual(results['cut'], results['extend'])
                self.assertNotEqual(results['original'], results['swap'])
                self.assertEqual([results[s]['trace'][0]['verdict'] for s in STEPS],
                                 ['fail']*6 + ['pass']*2)
            for tag in ([suffix] if suffix else ['-before', '', '-control']):
                data = report('forced-product'+tag)
                self.assertEqual((data['seed'], data['examples'], data['sha256']), (seed, rows, digest))
                self.assertEqual(set(data['workers']), {'short', 'prefix'} if tag == '-control' else PATHS)
                for path, groups in data['workers'].items():
                    self.assertEqual(set(groups), set(STEPS))
                    for name, group in groups.items():
                        category = 'exact'
                        if path == 'cobol' or (tag == '-before' and (path == 'c' or name != 'original')):
                            category = 'replay:error'
                        if (path, name) == ('short', 'extend'):
                            category = 'replay:error'
                        if (path, name) == ('prefix', 'longer'):
                            category = 'replay:event'
                        self.assertEqual(group['counts'], {category: 10})
            public = run(seed, forced=True)
            self.assertEqual(public, report('forced-product-public'+suffix))
            self.assertEqual(public['subsets'], {s: dict(exact=10, total=10) for s in STEPS})
        self.assertEqual(len(requests), 160)

    def test_mapped_regressions(self):
        old = report('tuple-replay-after')
        current = report('forced-product-mapped')
        self.assertEqual(current['histories'], old['histories'])
        self.assertEqual(set(current['workers']), PATHS)
        for path, groups in current['workers'].items():
            self.assertEqual(set(groups), set(old['workers']['python']))
            for group in groups.values():
                self.assertEqual(group['matched'], 0 if path == 'cobol' else 29)

    def test_generation_recheck(self):

        data = report('forced-side')
        distinct = set()
        self.assertEqual(set(data['workers']), PATHS)
        self.assertEqual(set(data['sources']), {'forced-1497187.json', 'forced-1497397.json'})
        for index, seed in enumerate((1497187, 1497397)):
            name = f'forced-{seed}.json'
            raw = (DIRECTORY / name).read_bytes()
            self.assertEqual(data['sources'][name],
                             dict(sha256=hashlib.sha256(raw).hexdigest(), start=index*64, count=64))
            batch = json.loads(raw)
            self.assertEqual(batch['seed'], seed)
            self.assertEqual([g['family'] for g in batch['batches']], ['tuple-copies', 'affine-copies'])
            for group in batch['batches']:
                self.assertEqual((len(group['inputs']), group['failures'], group['findings']), (32, 0, []))
                self.assertGreater(len({q['budget'] for q in group['inputs']}), 1)
            distinct.update(json.dumps(restore_seed(q), sort_keys=True) for _, q in cases(batch, None))
            for groups in data['workers'].values():
                self.assertEqual(groups[name], dict(matched=64, errors=0, differences=0))
        self.assertEqual(len(distinct), 128)
