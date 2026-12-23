import hashlib
import json
from pathlib import Path
import unittest

from wide_replay import envelope, mismatch, probes, ref, tape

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
        for stage in ('before','five','many','recheck'):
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
