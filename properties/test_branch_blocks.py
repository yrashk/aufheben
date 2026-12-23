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

    def test_unequal_limits_probe(self):
        from child_limits import cases
        examples = read('child-limits')['examples']
        self.assertEqual(examples, [dict(case=c) for c in cases()])
        history, = read('sbcl-pair-before')['batches']
        finding, = history['findings']
        self.assertEqual(finding['reduced'], examples[0]['case'])
        self.assertEqual(finding['first'], history['inputs'][0])
        self.assertIn(finding['first'], next(b for b in read('sbcl-pairs')['batches']
                                                if b['family'] == history['family'])['inputs'])
        self.assertEqual(finding['difference']['call'], 18)
        for index, example in enumerate(examples):
            case = example['case']
            run = oracle.record(case['program'], case['seed'], case['budget'])
            self.assertEqual(run['result']['draws'], [0, 0])
            if index == 0:
                self.assertEqual(len(run['trace']), 20)
                probe_event = run['trace'][-2]
                self.assertEqual(probe_event['draws'], [0, 1])
                self.assertEqual(probe_event['phase'], 'shrink')
                self.assertEqual(probe_event['verdict'], 'fail')
                self.assertIs(probe_event['accepted'], False)

    def test_shrunk_wide_child_records(self):
        batch, = read('branch-blocks-shrink')['batches']
        seen = set()
        for case in batch['inputs']:
            p = case['program']
            depth = len(p['steps']) - 2
            key = (depth, p['lo'] < 0)
            if key in seen:
                continue
            result = oracle.record(p, case['seed'], case['budget'])['result']
            if result['status'] != 'fail':
                continue
            seen.add(key)
            # Reconstruct nested V1 independently from the final draws.
            expected = b'\x01\x00\x00\x00\x05' * depth + b'\x02\x00\x00\x00'
            x, y = result['draws']
            self.assertEqual(x + y, p['fail_through'] if p['hi'] < 0 else p['fail_at'])
            for value in (x, y):
                width = (value if value >= 0 else ~value).bit_length() // 8 + 1
                expected += b'\x00\x0a' + width.to_bytes(4, 'little')
                expected += value.to_bytes(width, 'little', signed=True)
            self.assertEqual(payload(result['blob']), expected)
        self.assertEqual(seen, {(d, neg) for d in range(1, 6) for neg in (True, False)})
