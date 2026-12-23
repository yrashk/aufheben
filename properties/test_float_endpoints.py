import json
from pathlib import Path
import struct
import unittest

from float_endpoints import cases


class EndpointTests(unittest.TestCase):
    def test_published_domains_and_bits(self):
        source = Path(__file__).parent / 'reports/float-endpoints.json'
        inputs = [x['case'] for x in json.loads(source.read_text())['examples']]
        self.assertEqual(inputs, list(cases()))
        bits = set()
        for case in inputs:
            domain = case['program']
            self.assertEqual(domain['lo'], domain['hi'])
            bits.add(int.from_bytes(struct.pack('>d', domain['lo']), 'big'))
        expected = set(range(1, 129)) | set(range(2**52 - 32, 2**52 + 32))
        self.assertEqual(bits, expected | {n + 2**63 for n in expected})

    def test_decimal_regression(self):
        source = Path(__file__).parent / 'reports/sbcl-decimal-before.json'
        failures = [f for b in json.loads(source.read_text())['batches'] for f in b['findings']]
        self.assertEqual(len(failures), 2)
        first = failures[0]
        self.assertEqual(first['reduced']['budget'], 1)
        self.assertEqual(first['reduced']['program']['hi'], 9 * 2.**-1074)
        self.assertEqual(first['difference']['candidate'], 8 * 2.**-1074)

    def test_same_inputs_through_both_sbcl_fixes(self):
        directory = Path(__file__).parent / 'reports'
        def campaign(name):
            report = json.loads((directory / f'sbcl-{name}.json').read_text())
            return report['batches']
        original = campaign('zero-before')
        for name, failures in [('zero-before', 45), ('decimal-before', 8), ('floats', 0)]:
            batches = campaign(name)
            self.assertEqual(sum(b['failures'] for b in batches), failures)
            self.assertEqual([b['inputs'] for b in original], [b['inputs'] for b in batches])
