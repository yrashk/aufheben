import json
from pathlib import Path
import unittest

from branch_blocks import probe
from differential import oracle
from mixed_campaign import payload


def read(name):
    return json.loads((Path(__file__).parent / 'reports' / (name + '.json')).read_text())


class BranchBlocks(unittest.TestCase):
    def test_sibling_limit(self):
        batch, = read('branch-blocks-before')['batches']
        witness, = batch['findings']
        x = 1 << 480
        p = dict(kind='streams', lo=x, hi=x, fail_at=2*x,
                 steps=[['clone', 0], ['clone', 0], ['int', 1], ['int', 2]])
        self.assertEqual(witness['reduced'], dict(program=p, seed=0, budget=1))
        diff = witness['difference']
        self.assertEqual(diff['category'], 'result.blob')
        self.assertEqual(oracle.record(p, 0, 1)['result']['blob'], diff['rust'])
        self.assertNotEqual(diff['rust'], diff['candidate'])
        self.assertEqual(payload(diff['rust']), payload(diff['candidate']))
        self.assertEqual(len(payload(diff['rust'])), 148)

    def test_match_search_below_limit(self):
        case = probe()
        self.assertEqual(read('branch-probe')['batches'][0]['inputs'], [case])
        actual = oracle.record(case['program'], case['seed'], case['budget'])['result']['blob']
        old_go = 'AXicpcyxDQAACMOwFImFn/j/LZB6QjNktICuH7NkyYQS4gA8IgCa'
        self.assertNotEqual(actual, old_go)
        self.assertEqual(payload(actual), payload(old_go))
        self.assertEqual(len(payload(actual)), 143)

    def test_varied_tapes_reach_boundary(self):
        batch, = read('branch-blocks')['batches']
        sizes = []
        for case in batch['inputs']:
            result = oracle.record(case['program'], case['seed'], case['budget'])['result']
            sizes.append(len(payload(result['blob'])))
        self.assertEqual((min(sizes), max(sizes), sizes.count(300)), (97, 300, 6))
