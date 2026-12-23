import base64
import json
import runpy
from unittest import TestCase

from recording_widths import (REPORTS, SIZES, compression_edges, decimal_edges, long_distances,
                              measure, probes, raised_edges, signed_distances, suite, summary)
from mixed_campaign import payload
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

    def test_sign_padding_at_distance_boundaries(self):
        rows = list(probes(signed_distances()))
        before = report('-signed-before')
        for key, value in summary(rows).items():
            self.assertEqual(before[key], value)
        self.assertEqual(len(rows), 36)
        self.assertEqual(before['workers'].keys(), report()['workers'].keys())
        updated = report('-extended-signed-distances')['workers']
        for key, groups in before['workers'].items():
            r = groups['signed-distance']
            self.assertEqual(r['exact'] + r['envelope'], 36)
            if key in updated:
                self.assertEqual(r['exact'], 8)
                self.assertEqual(r['first']['envelope']['index'], 8)
        self.assertEqual(measure('python -S ../implementations/python/worker.py', rows),
                         before['workers']['python'])
        self.assertEqual(len({str(r[2]['lo']) for r in rows + self.rows + self.extra}), 640)
        # Require an actual long match. A repeated pattern alone does not
        # guarantee the encoder chose that distance. Verify its full output
        # against Rust before using the Python tokenizer as a witness.
        codec = runpy.run_path(str(REPORTS.parents[1] / 'implementations/python/hegel/short_deflate.py'))
        for i, distance in enumerate((256, 257, 384, 385, 512, 513, 768, 769, 999)):
            group = rows[4*i:4*i+4]
            bodies = []
            for index, (_, size, _, alt, run) in enumerate(group):
                other = base64.b64decode(alt)
                self.assertEqual(other[0], 0)
                body = other[1:]
                self.assertEqual(size, len(body))
                self.assertEqual(b'\x01' + codec['compress'](body),
                                 base64.b64decode(run['result']['blob']))
                self.assertIn((14 + index // 2, distance), [(n, d) for _, n, d in codec['tokens'](body)])
                bodies.append(body[10:])
            self.assertEqual([b[-1] for b in bodies], [127, 128, 0, 255])
            for pos, neg in (bodies[:2], bodies[2:]):
                self.assertEqual(bytes(v ^ 255 for v in pos), neg)

    def test_compression_must_save_space(self):
        codec = runpy.run_path(str(REPORTS.parents[1] / 'implementations/python/hegel/short_deflate.py'))
        rows = list(probes(compression_edges()))
        previous = report('-edges-before')
        for key, value in summary(rows).items():
            self.assertEqual(previous[key], value)
        self.assertEqual(previous['workers'].keys(), report()['workers'].keys())
        lagging = {'ada', 'cobol', 'fortran', 'lira', 'pascal', 'smalltalk'}
        for worker, groups in previous['workers'].items():
            result = groups['compression-edge']
            self.assertEqual(result['envelope'], 6 if worker in lagging else 0)
            self.assertEqual(result['exact'] + result['envelope'], 40)
        margins = []
        for _, size, _, _, run in rows:
            blob = run['result']['blob']
            body = payload(blob)
            packed = codec['compress'](body)
            margins.append(size - len(packed))
            expected = b'\1' + packed if len(packed) < size else b'\0' + body
            self.assertEqual(base64.b64decode(blob), expected)
            if size == len(packed):
                # A writer using <= would save the right value in the wrong form.
                wrong = dict(event=run['trace'][-1], blob=base64.b64encode(b'\1'+packed).decode())
                self.assertIsNone(replay_difference(run, wrong))
                self.assertEqual(replay_difference(run, wrong, exact_blob=True)['category'], 'replay:envelope')
        self.assertEqual(margins[:10:2], [-2, -1, 0, 1, 2])
        self.assertEqual(margins.count(0), 8)
        self.assertEqual(sum(m > 0 for m in margins), 6)

    def test_threshold_changes_only_the_verdict(self):
        rows = list(raised_edges())
        data = report('-raised')
        for key, value in summary(rows).items():
            self.assertEqual(data[key], value)
        self.assertEqual(data['workers'].keys(), report()['workers'].keys())
        for worker, groups in data['workers'].items():
            self.assertEqual(groups, {'raised': dict(exact=40, error=0, envelope=0, event=0, first={})},
                             worker)
        for raised, original in zip(rows, probes(compression_edges()), strict=True):
            self.assertEqual(raised[3], original[3])
            self.assertEqual(raised[4]['result']['blob'], original[4]['result']['blob'])
            self.assertEqual(raised[4]['trace'], [dict(original[4]['trace'][0], verdict='pass')])
        self.assertEqual(measure('python -S ../implementations/python/worker.py', rows),
                         data['workers']['python'])

    def test_combined_replay(self):
        rows = list(probes(suite()))
        result = report('-suite')
        self.assertEqual(len({str(row[2]['lo']) for row in rows}), 696)
        self.assertEqual(len(rows), 696)
        for key, value in summary(rows).items():
            self.assertEqual(result[key], value)
        self.assertEqual(result['workers'].keys(), report()['workers'].keys())
        for worker, groups in result['workers'].items():
            self.assertEqual(groups.keys(), result['counts'].keys())
            for key, count in result['counts'].items():
                self.assertEqual(groups[key], dict(exact=count, error=0, envelope=0, event=0, first={}),
                                 (worker, key))
        self.assertEqual(measure('python -S ../implementations/python/worker.py', rows),
                         result['workers']['python'])

    def test_results(self):
        for suffix, rows, paths, exact in [('', self.rows, 42, 24), ('-distance', self.extra, 22, 22),
                                           ('-recheck-all', self.rows, 2, 2),
                                           ('-recheck-distances', self.extra, 2, 2),
                                           ('-recheck-decimal', list(probes(decimal_edges())), 2, 2),
                                           ('-extended-all', self.rows, 10, 10),
                                           ('-extended-distances', self.extra, 10, 10),
                                           ('-extended-decimal', list(probes(decimal_edges())), 10, 10),
                                           ('-extended-signed-distances', list(probes(signed_distances())), 10, 10)]:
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
