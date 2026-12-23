import unittest

from choice_kind import examples, probes, ref
from test_wide_replay import DIRECTORY, report
from wide_replay import envelope, mismatch, payload, tape


class ChoiceKind(unittest.TestCase):
    def test_permutations(self):
        tags = dict(boolean=1, float=2, bytes=3, string=4, clone=5)
        cases = list(examples())
        self.assertEqual(len(cases), 20)
        self.assertEqual({(r['kind'], r['value'], r['compressed']) for r in cases},
                         {(k, x, c) for k in tags for x in [0,1] for c in [True,False]})
        for case in cases:
            variants = list(probes(case))
            self.assertEqual([v[0] for v in variants], ['original','unused','first','alone'])
            raw, unused, first, alone = [payload(v[1]['blob']) for v in variants]
            self.assertEqual(raw, tape(case['value']))
            self.assertEqual(alone[4], tags[case['kind']])
            self.assertEqual(unused, b'\2' + raw[1:] + alone[4:])
            self.assertEqual(first, b'\2' + alone[1:] + raw[4:])
            event = variants[0][2]
            self.assertEqual([v[2] for v in variants], [event, event, None, None])
            # A decoder that skips to the next integer or keeps unused bytes must fail.
            self.assertTrue(mismatch(dict(event=event, blob=envelope(raw)), None, raw))
            self.assertTrue(mismatch(dict(event=event, blob=envelope(unused)), event, raw))
            self.assertTrue(mismatch(dict(error='unsupported', event=event), None, raw))

    def test_reports(self):
        paths = report('legacy-tail-before')['workers'].keys() | {'lira'}
        for stage in ('before','lira','compat','compat-raw','compat-compressed'):
            data = report('choice-kind-' + stage)
            self.assertEqual((data['hegeltest'], data['libhegel']), (ref.h.__version__, ref.h._native.version()))
            cases = [c for c in examples() if stage in ('before','lira','compat')
                     or c['compressed'] == (stage == 'compat-compressed')]
            self.assertEqual(data['examples'], cases)
            expected = paths if stage == 'before' else {'lira' if stage == 'lira' else 'rattle-compat'}
            self.assertEqual(data['workers'].keys(), expected)
            for key, row in data['workers'].items():
                n = len(cases)
                if key == 'lira' and stage == 'before':
                    n = 0
                if key == 'rattle-compat':
                    n = sum(not c['compressed'] for c in cases)
                self.assertEqual(row['matched'], n)
                self.assertEqual(row['groups'].keys(), {'original','unused','first','alone'})
                for name, group in row['groups'].items():
                    gap = len(cases) - n
                    self.assertEqual(group['matched'], n)
                    self.assertEqual(group['untested'], gap if name in ('first','alone') else 0)
                    self.assertEqual(group['differences'], gap - group['untested'])

    def test_lira_legacy(self):
        for subset in ['sign','tail']:
            for suffix in ('-old',''):
                data = report('legacy-' + subset + '-lira' + suffix)
                control = report('legacy-' + subset + '-cobol')
                for field in ('seed','count','examples','libhegel','hegeltest'):
                    self.assertEqual(data[field], control[field])
                row = data['workers']['lira']
                if suffix:
                    self.assertEqual(row['matched'], 0)
                    self.assertEqual(row['groups']['legacy']['differences'], 274)
                else:
                    self.assertEqual(row, control['workers']['cobol'])
        guide = (DIRECTORY.parents[1] / 'implementations/lira/examples/README.md').read_text()
        for name, req, _, _ in probes(dict(kind='boolean', value=1, compressed=False)):
            if name in ('unused','first'):
                self.assertIn(req['blob'], guide)
