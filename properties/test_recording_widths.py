import base64
import json
from unittest import TestCase

from recording_widths import REPORTS, SIZES, decimal_edges, long_distances, measure, probes, summary
from recheck import replay_difference


def report(suffix=''):
    return json.loads((REPORTS / f'recording-widths{suffix}.json').read_text())


class RecordingWidths(TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rows = list(probes())
        cls.extra = list(probes(long_distances()))

    def test_subsets(self):
        data = report()
        self.assertEqual(data['counts'], dict(historical=375, boundary=65, generated=95, fresh=62))
        self.assertEqual(len({str(row[2]['lo']) for row in self.rows}), 597)
        self.assertTrue(set(SIZES) <= {row[1] for row in self.rows})
        self.assertEqual([row[1] for row in self.extra], [409, 410, 537, 538, 793, 794, 1024])
        self.assertEqual(len({str(row[2]['lo']) for row in self.rows+self.extra}), 604)
        self.assertEqual(sum(base64.b64decode(row[-1]['result']['blob'])[0] for row in self.rows), 323)
        for _, _, _, other, run in self.rows:
            self.assertNotEqual(base64.b64decode(other)[0], base64.b64decode(run['result']['blob'])[0])
        prior = report('-before')
        self.assertEqual(prior['sha256'], data['sha256'])
        self.assertEqual(prior['counts'], data['counts'])
        self.assertEqual(set(data['workers']) - set(prior['matched']), {'ada', 'lira', 'fortran'})
        block = prior['blocked']['ada']
        _, _, program, _, run = self.rows[block['index']]
        req = dict(op='replay', program=program, blob=run['result']['blob'])
        self.assertEqual(len(json.dumps(req)), block['length'])

    def test_decimal_edges(self):
        rows = list(probes(decimal_edges()))
        self.assertEqual([r[1] for r in rows], [435]*8 + [436]*4 + [1024]*4)
        old = report('-decimal-before')
        current = report('-decimal')
        for result in (old, current):
            for key, value in summary(rows).items():
                self.assertEqual(result[key], value)
        first = old['workers']['clever']['decimal']
        self.assertEqual((first['error'], first['envelope']), (8, 8))
        self.assertEqual(first['first']['error']['index'], 7)
        values = [case['program']['lo'] for _, case in decimal_edges()]
        self.assertEqual(values[6:8], [10**1023, -10**1023])
        self.assertEqual(sum(len(str(x)) > 1024 for x in values), 8)
        self.assertEqual(current['workers'].keys(), report()['workers'].keys())
        for groups in current['workers'].values():
            row = groups['decimal']
            self.assertEqual(sum(row[key] for key in ('exact', 'envelope', 'error', 'event')), 16)
        self.assertEqual(current['workers']['clever']['decimal']['exact'], 16)
        odin = current['workers']['odin']['decimal']
        self.assertEqual((odin['event'], odin['first']['event']['index']), (2, 9))
        self.assertEqual(odin['first']['event']['difference']['category'], 'replay:tape')
        self.assertEqual(measure('python -S ../implementations/python/worker.py', rows),
                         current['workers']['python'])

    def test_results(self):
        for suffix, rows, paths, exact in [('', self.rows, 42, 24), ('-distance', self.extra, 22, 22),
                                           ('-recheck-all', self.rows, 2, 2),
                                           ('-recheck-distances', self.extra, 2, 2),
                                           ('-recheck-decimal', list(probes(decimal_edges())), 2, 2)]:
            data = report(suffix)
            for key, value in summary(rows).items():
                self.assertEqual(data[key], value)
            self.assertEqual(len(data['workers']), paths)
            complete = 0
            for worker, groups in data['workers'].items():
                self.assertEqual(set(groups), set(data['counts']))
                for group, r in groups.items():
                    self.assertEqual(sum(r[k] for k in ('event', 'error', 'exact', 'envelope')),
                                     data['counts'][group])
                    for category in ('event', 'error', 'envelope'):
                        self.assertEqual(category in r['first'], bool(r[category]))
                        if r[category]:
                            witness = r['first'][category]
                            case = rows[witness['index']]
                            self.assertEqual((group, witness['size']), case[:2])
                            self.assertIn(witness['input'], ('canonical', 'alternate'))
                complete += sum(r['exact'] for r in groups.values()) == len(rows)
                if worker in ('python', 'python-frontend'):
                    script = 'worker' if worker == 'python' else 'frontend_worker'
                    self.assertEqual(measure(f'python -S ../implementations/python/{script}.py', rows), groups)
            self.assertEqual(complete, exact)

    def test_wrong_bytes_and_wrong_values_are_distinct(self):
        _, _, _, alternate, run = self.rows[0]
        answer = dict(blob=alternate, event=run['trace'][-1])
        self.assertIsNone(replay_difference(run, answer))
        self.assertEqual(replay_difference(run, answer, exact_blob=True)['category'], 'replay:envelope')
        answer['event'] = dict(answer['event'], draws=[False])
        self.assertEqual(replay_difference(run, answer, exact_blob=True)['category'], 'replay:event')
