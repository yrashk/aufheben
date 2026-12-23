import json
from pathlib import Path
import unittest

from replay_divergence import probes, run


def report(suffix):
    path = Path(__file__).parent / 'reports' / f'replay-divergence{suffix}.json'
    return json.loads(path.read_text())


class ReplayDivergence(unittest.TestCase):
    def test_evidence(self):
        controls = {'quiet', 'compatible', 'retry'}
        before = report('-before')['subsets']
        requests = set()
        for suffix, seed in [('', 1475001), ('-fresh', 1475117)]:
            measured = run(seed)
            self.assertEqual(measured, report(suffix))
            self.assertEqual(measured['subsets'].keys(), before.keys())
            rows = list(probes(seed))
            self.assertEqual(len(rows), 122)
            self.assertTrue(any(len(p['path']) >= 2 and max(p['path']) and p['cut']
                                for _, p, _ in rows))
            for name, p, _ in rows:
                requests.add(json.dumps(p, sort_keys=True))
                count = 1 if name in ('F279', 'F280') else 12
                self.assertEqual(measured['subsets'][name], dict(exact=count, total=count))
                old = before[name]
                self.assertEqual(old['total'], count)
                self.assertEqual(old['exact'], count if name in controls else 0)
                if not suffix and name not in controls:
                    first = old['first']
                    self.assertEqual(rows[first['index']][:2], (name, first['program']))
                    self.assertNotEqual(first['native'], first['original'])
        self.assertEqual(len(requests), 232)

    def test_minimal_failures(self):
        rows = report('-before')['subsets']
        warning = rows['F279']['first']
        self.assertEqual(warning['original']['calls'], [[]] * 4)
        self.assertIn('position 0,', warning['original']['lines'][0])
        self.assertEqual(warning['native']['lines'], [])
        clone = rows['F280']['first']
        self.assertEqual(clone['original']['calls'], [['cloned']])
        self.assertEqual(clone['native']['status'], 'miss')
        for name in ('F279', 'F280'):
            self.assertEqual(run(1475001, name)['subsets'], {name: dict(exact=1, total=1)})
