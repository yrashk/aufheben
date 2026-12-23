import json
from pathlib import Path
import unittest

from oracle import record
from reference import encode
from seed_boundaries import cases


class SeedTransport(unittest.TestCase):
    def test_checked_in_inputs(self):
        source = Path(__file__).parent / 'reports/seed-boundaries.json'
        published = json.loads(source.read_text())['examples']
        self.assertEqual(published, [dict(case=c) for c in cases()])
        self.assertEqual(len(published), 60)
        self.assertEqual(len({json.dumps(encode(item)) for item in published}), 60)

    def test_neighboring_seed_bits_reach_the_sampler(self):
        traces = {}
        for case in cases():
            if case['program']['kind'] == 'boolean':
                seed = case['seed']
                events = record(case['program'], seed, case['budget'])['trace']
                traces[seed] = ''.join('1' if e['draws'][0] else '0' for e in events)
        self.assertEqual(len(set(traces.values())), 10)
        for lo in (2**53, 2**63 - 1, 2**63, 2**64 - 2):
            self.assertEqual(float(lo), float(lo+1))
            self.assertNotEqual(traces[lo], traces[lo+1])
        self.assertEqual(traces[2**53][:8], '00111011')
        self.assertEqual(traces[2**53+1][:8], '01101110')

    def test_signed_edge_tags(self):
        self.assertEqual(encode(-(2**63)), ['integer', '-9223372036854775808'])
        self.assertEqual(encode(2**63-1), 2**63-1)
        self.assertEqual(encode(2**64-1), ['integer', '18446744073709551615'])
