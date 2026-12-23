import unittest
from collections import Counter

from legacy_sign import probes, ref, schedules
from test_wide_replay import DIRECTORY, report
from wide_replay import mismatch, payload, envelope


class LegacySigns(unittest.TestCase):
    def test_paired_tags(self):
        old = report('legacy-sign-before')
        expanded = report('legacy-sign-expanded')
        cases = list(schedules(expanded['seed'], expanded['count']))
        self.assertEqual(expanded['examples'], cases)
        self.assertEqual(expanded['seed'], old['seed'])
        self.assertEqual(old['examples'], report('legacy-sign-fortran')['examples'])
        self.assertTrue(all(case in cases for case in old['examples']))
        self.assertEqual(len({tuple(sorted(c.items())) for c in cases}), len(cases))
        self.assertEqual(Counter(c['bits'] for c in cases), {8:48, 16:54, 32:54, 64:56, 128:62})
        for a, b in zip(cases[::2], cases[1::2], strict=True):
            self.assertEqual(b, dict(a, tag=a['tag'] + 5))
            self.assertEqual(a['bits'], 8 << a['tag'])
            signed, unsigned = list(probes(a)), list(probes(b))
            for group in (signed, unsigned):
                self.assertEqual([v[0] for v in group],
                                 ['original', 'legacy', 'moved_window', 'other_domain', 'short'])
                self.assertEqual([v[2]['verdict'] if v[2] else None for v in group],
                                 ['fail', 'fail', 'pass', None, None])
                self.assertEqual(group[1][1]['blob'], group[2][1]['blob'])
                self.assertEqual(group[1][1]['blob'], group[3][1]['blob'])
                self.assertEqual(payload(group[4][1]['blob']), payload(group[1][1]['blob'])[:-1])
            left, right = [payload(g[1][1]['blob']) for g in (signed, unsigned)]
            self.assertEqual(right, left[:5] + bytes([b['tag']]) + left[6:])
            self.assertEqual(len(left[6:])*8, a['bits'])
            self.assertGreaterEqual(left[-1], 128)
            for group, is_signed in [(signed, True), (unsigned, False)]:
                value = int.from_bytes(left[6:], 'little', signed=is_signed)
                expected = group[1][2]
                self.assertEqual(expected['draws'], ref.encode([value]))
                # Even a matching verdict cannot conceal the opposite value
                # or a worker that returns the legacy input unchanged.
                other = unsigned if is_signed else signed
                wrong = dict(event=other[1][2], blob=envelope(other[1][3]))
                self.assertTrue(mismatch(wrong, expected, group[1][3]))
                stale = dict(event=expected, blob=group[1][1]['blob'])
                self.assertTrue(mismatch(stale, expected, group[1][3]))

    def test_reports(self):
        paths = report('wide-streams-before')['workers'].keys() | {'fortran'}
        for stage in ['before', 'fortran', 'expanded']:
            data = report('legacy-sign-' + stage)
            self.assertEqual((data['hegeltest'], data['libhegel']), (ref.h.__version__, ref.h._native.version()))
            self.assertEqual(data['workers'].keys(), {'fortran'} if stage == 'fortran' else paths)
            n = len(data['examples'])
            self.assertEqual(n, 274 if stage == 'expanded' else 140)
            for key, row in data['workers'].items():
                missing = stage == 'before' and key == 'fortran'
                self.assertEqual(row['matched'], 0 if missing else n)
                self.assertEqual(row['groups'].keys(), {'original','legacy','moved_window','other_domain','short'})
                for name, group in row['groups'].items():
                    skipped = missing and name in ('other_domain', 'short')
                    self.assertEqual(group['untested'], n if skipped else 0)
                    self.assertEqual(group['differences'], n if missing and not skipped else 0)
                    self.assertEqual(group['matched'], row['matched'])

    def test_fortran_replay(self):
        for subset in ['original', 'suffix', 'streams']:
            prior = report('wide-' + subset + '-seven')
            for suffix in ('-old', ''):
                data = report('wide-' + subset + '-fortran' + suffix)
                for field in ('sources', 'hegeltest', 'libhegel'):
                    self.assertEqual(data[field], prior[field])
                row = data['workers']['fortran']
                if suffix:
                    self.assertEqual(row['matched'], 0)
                    self.assertEqual(row['groups']['original']['differences'], 80)
                else:
                    self.assertEqual(row, prior['workers']['ada'])
        scalar = report('scalar-tapes-fortran')
        self.assertEqual(scalar['sha256'], report('scalar-tapes-seven')['sha256'])
        self.assertEqual(scalar['workers']['fortran'], dict(matched=scalar['counts'], differences={}))
        folder = DIRECTORY.parents[1] / 'implementations/fortran'
        self.assertIn((folder/'replay.f90').read_text(), (folder/'README.md').read_text())
