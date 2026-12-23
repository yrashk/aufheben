import json
from pathlib import Path
import unittest

from stacked_replay import probes, run


def report(suffix=''):
    return json.loads((Path(__file__).parent / 'reports' / f'stacked-replay{suffix}.json').read_text())


class StackedReplay(unittest.TestCase):
    def test_public_replay(self):
        before = report('-before')
        counts = {'F278': 1, 'last': 12, 'reverse': 12, 'survivor': 12, 'fixed': 12, 'silent': 12}
        unique = set()
        for suffix, seed in [('', 1473801), ('-fresh', 1474199)]:
            actual = run(seed)
            self.assertEqual(actual, report(suffix))
            self.assertEqual(actual['subsets'], {
                k: dict(exact=n, total=n) for k, n in counts.items()
            })
            for name, p in probes(seed):
                unique.add(json.dumps(p, sort_keys=True))
                if not suffix:
                    old = before['subsets'][name]
                    self.assertEqual(old['total'], counts[name])
                    if name in ('fixed', 'silent'):
                        self.assertEqual(old, actual['subsets'][name])
                    else:
                        self.assertEqual(old['exact'], 0)
                        witness = old['first']
                        self.assertTrue(witness['native']['hints'])
                        self.assertFalse(witness['original']['hints'])
                        self.assertEqual(witness['native']['calls'], witness['original']['calls'])
        self.assertEqual(len(unique), 121)

    def test_minimal_witness(self):
        row = report('-before')['subsets']['F278']['first']
        self.assertEqual(row['program'], next(probes(1473801))[1])
        self.assertEqual(row['native']['hints'], row['program']['blobs'])
        self.assertEqual(row['original']['errors'], [['KeyError', [0], ['reading_1 = 0']]])
        self.assertEqual(run(1473801, 'F278')['subsets'], {'F278': dict(exact=1, total=1)})
