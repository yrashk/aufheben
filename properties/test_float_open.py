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
            self.assertEqual(json.dumps(report, sort_keys=True),
                             json.dumps(json.loads(path.read_text()), sort_keys=True))
        rows = groups['closed']['examples']
        self.assertEqual({(r['case']['program']['width'], r['region']) for r in rows},
                         {(w, region) for w in (32, 64) for region in ('tiny','normal','zero','unit')})
        self.assertEqual({r['case']['budget'] for r in rows}, {1,2,10,11,24})

    def test_directed_edges(self):
        groups = generate(1469217, 48, edges=True)
        for name, report in groups.items():
            path = Path(__file__).parent/'reports'/f'float-edge-{name}.json'
            self.assertEqual(json.dumps(report, sort_keys=True),
                             json.dumps(json.loads(path.read_text()), sort_keys=True))
        self.assertEqual({(x['region'], x['case']['program']['width'], x['case']['program']['hi'] <= 0)
                          for x in groups['both']['examples']},
                         {(r, w, sign) for r in ('tiny','normal') for w in (32,64) for sign in (True,False)})

    def test_excluding_last_subnormal_changes_minimum(self):
        for width in (32, 64):
            normal = 2.**(-126 if width == 32 else -1022)
            p = dict(variants(width, 'normal', 0, 0, True))['upper']
            event, = oracle.record(p, 0, 1)['trace']
            bounds = event['choice_nodes'][0]['constraints']
            self.assertEqual(bounds['smallest_nonzero_magnitude'], normal)
            bounds['smallest_nonzero_magnitude'] = 2.**(-149 if width == 32 else -1074)
            with self.assertRaisesRegex(ValueError, 'invalid float choice'):
                oracle.validate_float(p, event)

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

    def test_open_bound_replay(self):
        from float_open_replay import probes
        from float_bounds import verify
        from unittest.mock import patch
        directory = Path(__file__).parent / 'reports'
        items = list(probes())
        by_name = {x['name']: x for x in items}
        self.assertEqual(len(by_name), 72)
        paths = set()
        for name in ('float-open-six', 'float-open-recheck'):
            paths.update(json.loads((directory / f'{name}.json').read_text())['workers'])
        self.assertEqual(len(paths), 36)
        for suffix, expected in [('', paths), ('-compat', {'rattle-compat'})]:
            report = json.loads((directory / f'float-open-change{suffix}.json').read_text())
            self.assertEqual(report['examples'], items)
            self.assertEqual(report['workers'], dict.fromkeys(expected, {}))
            self.assertEqual((report['hegeltest'], report['libhegel']), ('0.6.1', '0.53.8'))
        pairs = 0
        for name, short in by_name.items():
            if name.endswith('/closed'):
                other = by_name[name.replace('/closed', '/both')]
                self.assertEqual(short['event'], other['event'])
                self.assertEqual(short['blob'], other['blob'])
            if not name.endswith('/short'):
                continue
            pairs += 1
            first = by_name[name.replace('/short', '/first')]
            self.assertEqual(short['excluded'], first['program'])
            self.assertEqual(short['event']['draws'], first['event']['draws'])
            self.assertNotEqual(short['blob'], first['blob'])
            # A worker checking only the projected value admits the short tape.
            accepted = dict(event=short['event'], blob=short['blob'])
            with patch('float_bounds.request', return_value=accepted):
                self.assertEqual(verify(None, short)['stage'], 'changed bounds')
            with patch('float_bounds.request', return_value={'error': 'always reject'}):
                self.assertEqual(verify(None, first)['stage'], 'replay')
        self.assertEqual(pairs, 12)
