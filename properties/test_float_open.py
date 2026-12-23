import json
from pathlib import Path
import unittest

from float_open import generate, validate, variants
import oracle


class OpenFloats(unittest.TestCase):
    def test_schedules(self):
        groups = generate(1469123, 64)
        for key, report in groups.items():
            path = Path(__file__).parent/'reports'/f'float-open-{key}.json'
            self.assertEqual(report, json.loads(path.read_text()))
        rows = groups['closed']['examples']
        self.assertEqual({(r['case']['program']['width'], r['region']) for r in rows},
                         {(w, region) for w in (32, 64) for region in ('tiny','normal','zero','unit')})
        self.assertEqual({r['case']['budget'] for r in rows}, {1,2,10,11,24})

    def test_zero_sign_and_width(self):
        for width in (32, 64):
            for region in ('zero', 'tiny', 'unit', 'normal'):
                programs = dict(variants(width, region, 0, 0, False))
                runs = {k: oracle.record(p, 1, 11)['trace'] for k,p in programs.items()}
                validate(runs)
                p = programs['both']
                wrong = dict(p, lo_open=False)
                runs['both'] = oracle.record(wrong, 1, 11)['trace']
                with self.assertRaises(ValueError):
                    validate(runs)
                with self.assertRaises(ValueError):
                    oracle.validate_float(p, runs['both'][0])
                if region == 'zero':
                    self.assertEqual(runs['closed'][0]['draws'], [['f64', '0000000000000000']])
