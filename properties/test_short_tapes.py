import base64
from collections import Counter
import json
from pathlib import Path
import unittest
import zlib

import reference as ref
from short_tapes import cases


class ShortTapes(unittest.TestCase):
    def test_published_cases_and_reference_writer(self):
        report = json.loads((Path(__file__).parent / 'reports/short-tapes.json').read_text())
        self.assertEqual(report['examples'], [dict(case=c) for c in cases()])
        self.assertEqual(report['libhegel'], ref.h._native.version())
        self.assertEqual(report['hegeltest'], ref.h.__version__)
        counts = Counter()
        widths = set()
        for case in cases():
            x = case['program']['lo']
            # One sign bit in addition to the non-redundant magnitude bits.
            width = 1 + (x if x >= 0 else ~x).bit_length() // 8
            widths.add(width)
            raw = bytes([1, 0, 0, 0, 0, 10, width, 0, 0, 0]) + x.to_bytes(width, 'little', signed=True)
            compressed = zlib.compress(raw)
            if len(compressed) < len(raw):
                expected = b'\x01' + compressed
                counts['compressed'] += 1
            else:
                expected = b'\x00' + raw
                counts['tie' if len(compressed) == len(raw) else 'shorter raw'] += 1
            result = ref.record(case['program'], case['seed'], budget=case['budget'])['result']
            self.assertEqual(result['draws'], [x])
            self.assertEqual(base64.b64decode(result['blob'], validate=True), expected, x)
        self.assertEqual(widths, set(range(1, 9)))
        self.assertEqual(counts, {'compressed': 19, 'tie': 32, 'shorter raw': 103})
