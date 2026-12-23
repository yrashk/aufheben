import hashlib
import json
from pathlib import Path
import unittest

from wide_replay import payload, envelope, mismatch, probes, ref, tape

DIRECTORY = Path(__file__).parent / 'reports'


def report(name):
    return json.loads((DIRECTORY / f'{name}.json').read_text())


class WideReplay(unittest.TestCase):
    def test_replay_law(self):
        sources = {}
        cases = []
        for side in ('near', 'far'):
            name = f'translate-integer-{side}.json'
            raw = (DIRECTORY / name).read_bytes()
            items = json.loads(raw)['examples']
            sources[name] = dict(start=len(cases), count=len(items), sha256=hashlib.sha256(raw).hexdigest())
            cases.extend(x['case'] for x in items)
        self.assertEqual(len(cases), 80)
        labels = {'original','raw','compressed','extended','singleton','raise_floor',
                  'lower_ceiling','exclude_low','exclude_high','truncated'}
        for case in cases:
            variants = list(probes(case))
            self.assertEqual({v[0] for v in variants}, labels)
            self.assertEqual(len(variants), 10)
            self.assertEqual(len({v[3] for v in variants}), 1)
            self.assertEqual([v[2]['verdict'] if v[2] else None for v in variants],
                             ['fail']*5 + ['pass']*2 + [None]*3)
        for stage in ('before','five','many','recheck','pascal-before','pascal'):
            data = report('wide-replay-' + stage)
            self.assertEqual((data['hegeltest'], data['libhegel']), (ref.h.__version__, ref.h._native.version()))
            self.assertEqual(data['sources'], sources)
            for worker in data['workers'].values():
                self.assertEqual(worker['groups'].keys(), labels)
                skipped = worker['groups']['original']['differences']
                for name, group in worker['groups'].items():
                    self.assertEqual(group['matched'] + group['differences'] + group['untested'], 80)
                    self.assertEqual(group['untested'], skipped if name in
                                     ('exclude_low','exclude_high','truncated') else 0)
                    self.assertEqual(bool(group['differences']), 'first' in group)
                    if 'first' in group:
                        self.assertIn(group['first']['index'], range(80))
                        self.assertTrue(group['first']['difference'])
                    self.assertGreaterEqual(group['matched'], worker['matched'])
                self.assertEqual(worker['matched'], 80-skipped)

    def test_coverage(self):
        def counts(stage):
            return {k:v['matched'] for k,v in report('wide-replay-'+stage)['workers'].items()}
        before = counts('before')
        self.assertEqual(before, dict(blood=73, dart=0, smalltalk=0, prolog=0, logtalk=0))
        others = counts('many')
        self.assertTrue(others.keys().isdisjoint(before))
        gaps = {k:v for k,v in others.items() if v < 80}
        self.assertEqual(gaps, dict(v=73, zig=73, nassersala=56, semantical=56))
        self.assertEqual(counts('five'), dict.fromkeys(before, 80))
        self.assertEqual(counts('recheck'), dict.fromkeys(gaps, 80))
        paths = report('translate-check')['workers'].keys() | report('translate-last')['workers'].keys()
        self.assertEqual(paths, others.keys() | before.keys())
        older, five = report('scalar-tapes-after'), report('scalar-tapes-five')
        for field in ('sha256', 'hegeltest', 'libhegel', 'counts', 'cases', 'seed'):
            self.assertEqual(older[field], five[field])
        self.assertEqual(five['workers'].keys(), before.keys())
        for row in five['workers'].values():
            self.assertEqual(row['matched'], five['counts'])
            self.assertFalse(row['differences'])

    def test_nested_suffixes(self):
        names = {'original'} | {kind + '_' + codec
            for kind in ('complete_child', 'short_child', 'undeclared_child')
            for codec in ('raw', 'compressed')}
        for side in ('near', 'far'):
            for item in report('translate-integer-' + side)['examples']:
                variants = list(probes(item['case'], suffix=True))
                self.assertEqual({v[0] for v in variants}, names)
                self.assertEqual(len(variants), 7)
                self.assertEqual([v[2] is None for v in variants],
                                 [False, False, False, True, True, False, False])
                # One count byte is the entire difference between a rejected
                # declared record and the accepted trailing bytes.
                short, trailing = [payload(variants[i][1]['blob']) for i in (3, 5)]
                self.assertEqual(short[0], 2)
                self.assertEqual(trailing, b'\1' + short[1:])
                self.assertEqual(payload(variants[1][1]['blob'])[:-1], short)
        previous = report('wide-replay-before')
        workers = previous['workers'].keys() | report('wide-replay-many')['workers'].keys()
        for stage, paths in [('before', {'pascal', 'dart'}), ('many', workers), ('pascal', {'pascal'})]:
            data = report('wide-tail-' + stage)
            for field in ('sources', 'hegeltest', 'libhegel'):
                self.assertEqual(data[field], previous[field])
            self.assertEqual(data['workers'].keys(), paths)
            for key, worker in data['workers'].items():
                unsupported = key == 'pascal' and stage == 'before'
                self.assertEqual(worker['matched'], 0 if unsupported else 80)
                self.assertEqual(worker['groups'].keys(), names)
                for name, group in worker['groups'].items():
                    skipped = unsupported and name.startswith('short_child')
                    self.assertEqual(group['untested'], 80 if skipped else 0)
                    self.assertEqual(group['matched'], worker['matched'])
                    self.assertEqual(group['differences'], 80 if unsupported and not skipped else 0)
        for stage, count in [('pascal-before', 0), ('pascal', 80)]:
            self.assertEqual(report('wide-replay-' + stage)['workers']['pascal']['matched'], count)
        scalar = report('scalar-tapes-pascal')
        self.assertEqual(scalar['sha256'], report('scalar-tapes-five')['sha256'])
        self.assertEqual(scalar['workers']['pascal'], dict(matched=scalar['counts'], differences={}))
        folder = DIRECTORY.parents[1] / 'implementations/pascal'
        self.assertIn((folder/'replay.pas').read_text(), (folder/'README.md').read_text())

    def test_mutations(self):
        self.assertEqual(tape(-128)[10:], b'\x80')
        self.assertEqual(tape(128)[10:], b'\x80\x00')
        self.assertEqual(tape(-129)[10:], b'\x7f\xff')
        case = report('translate-integer-far')['examples'][1]['case']
        (_, _, failure, raw), *rest = probes(case)
        passing = next(expected for name, _, expected, _ in rest if name == 'raise_floor')
        good = dict(event=passing, blob=envelope(raw))
        self.assertIsNone(mismatch(good, passing, raw))
        self.assertTrue(mismatch(dict(error='did not reproduce'), passing, raw))
        self.assertTrue(mismatch(dict(good, event=failure), passing, raw))
        self.assertTrue(mismatch(dict(good, blob=envelope(raw[:-1])), passing, raw))
        self.assertTrue(mismatch(dict(good, error='out of bounds'), None, raw))
        self.assertTrue(mismatch(good, None, raw))
