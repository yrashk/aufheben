import json
from pathlib import Path
import unittest

from long_tapes import program
from mixed_campaign import payload
import reference


class LongTapes(unittest.TestCase):
    def test_signed_width_and_envelope(self):
        for size in (127, 128, 129, 137, 141, 146, 147):
            for negative in (False, True):
                for period in (1, 129):
                    p = program(size, period, 0, negative)
                    x = p['lo']
                    self.assertLessEqual(abs(x).bit_length(), 1088)
                    width = size - 10
                    expected = bytes([1, 0, 0, 0, 0, 10, width, 0, 0, 0])
                    expected += x.to_bytes(width, 'little', signed=True)
                    result = reference.record(p, 0, budget=1)['result']
                    self.assertEqual(result['draws'], [x])
                    self.assertEqual(payload(result['blob']), expected)

    def test_same_choices_different_envelopes(self):
        path = Path(__file__).parent / 'reports/long-tapes-before.json'
        batch, = json.loads(path.read_text())['batches']
        witness, = batch['findings']
        case = witness['reduced']
        self.assertEqual(case, dict(program=program(129, 1, 0, False), seed=0, budget=1))
        difference = witness['difference']
        self.assertEqual(difference['category'], 'result.blob')
        result = reference.record(case['program'], 0, budget=1)['result']
        self.assertEqual(result['blob'], difference['rust'])
        self.assertNotEqual(result['blob'], difference['candidate'])
        self.assertEqual(payload(result['blob']), payload(difference['candidate']))
