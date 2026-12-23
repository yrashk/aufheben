import base64
from copy import deepcopy
import zlib
import unittest

from projection_replay import frames, inputs, probes, samples, tails, variants
from test_wide_replay import report
from wide_replay import envelope, mismatch, payload, tape


class ProjectionReplay(unittest.TestCase):
    def test_changed_formula(self):
        row = samples(1473101)[0]
        self.assertEqual((row['seed'], row['raw']), (0, -1))
        cases = {k: (req, event, raw) for k, req, event, raw in probes(row)}
        req, expected, raw = cases['filtered']
        self.assertEqual(expected['draws'], [4])
        self.assertEqual(expected['choice_nodes'][0]['value'], -1)
        self.assertEqual(cases['raised'][1]['verdict'], 'pass')
        self.assertEqual(cases['lowered'][1]['verdict'], 'pass')
        good = dict(event=expected, blob=req['blob'])
        self.assertIsNone(mismatch(good, expected, raw))
        # A changed predicate must never reuse the previous failure decision.
        for name in ('raised', 'lowered', 'rejected', 'excluded'):
            self.assertTrue(mismatch(good, *cases[name][1:]))
        for field in ('choice', 'draws', 'tape'):
            bad = deepcopy(good)
            if field == 'choice':
                bad['event']['choice_nodes'][0]['value'] = 4
            elif field == 'draws':
                bad['event']['draws'] = [-1]
            else:
                bad['blob'] = envelope(tape(4))
            self.assertTrue(mismatch(bad, expected, raw))

    def test_first_stream_is_independent(self):
        row = samples(1473611)[0]
        for nested in (False, True):
            cases = {k: (req, result, raw) for k, req, result, raw
                     in probes(dict(row, compressed=nested), frames)}

            def streams(name):
                data = base64.b64decode(cases[name][0]['blob'], validate=True)
                self.assertEqual(data[0], 1)
                return data[1:]

            first = streams('single')
            body = zlib.decompress(first)
            self.assertEqual(int.from_bytes(body[:4], 'little'), 2 if nested else 1)
            self.assertEqual(streams('extra_byte'), first + b'X')
            self.assertEqual(streams('second_stream'), first + zlib.compress(tape(0)))
            self.assertEqual(streams('missing_checksum'), first[:-1])
            bad = streams('bad_second')[len(first):]
            self.assertEqual(streams('bad_first'), bad + first)
            with self.assertRaises(zlib.error):
                zlib.decompress(bad)
            # Joining the two members would restore the entire valid recording.
            split = zlib.decompressobj()
            self.assertEqual(split.decompress(streams('split_record')), body[:-1])
            self.assertEqual(zlib.decompress(split.unused_data), body[-1:])
            _, event, raw = cases['single']
            good = dict(event=event, blob=envelope(raw))
            for name in ('single', 'extra_byte', 'second_stream', 'bad_second'):
                self.assertIsNone(mismatch(good, *cases[name][1:]))
                self.assertTrue(mismatch(good, *cases[name + '_pass'][1:]))
            for name in ('bad_first', 'missing_checksum', 'split_record'):
                self.assertIsNone(cases[name][1])
                self.assertTrue(mismatch(good, *cases[name][1:]))

    def test_declared_tail(self):
        row = samples(1473413)[0]
        for compressed in (False, True):
            cases = {k: (req, expected, raw) for k, req, expected, raw
                     in probes(dict(row, compressed=compressed), tails)}
            complete, failure, raw = cases['complete_child']
            short, error, _ = cases['short_child']
            ignored, expected, _ = cases['undeclared_child']
            self.assertEqual(payload(complete['blob'])[:-1], payload(short['blob']))
            self.assertEqual(payload(short['blob'])[4:], payload(ignored['blob'])[4:])
            self.assertIsNone(error)
            self.assertEqual(failure, expected)
            self.assertEqual(raw, tape(row['raw']))
            good = dict(event=failure, blob=envelope(raw))
            self.assertIsNone(mismatch(good, failure, raw))
            # Blind prefix readers, tape echoes and cached verdicts must all fail.
            self.assertTrue(mismatch(good, error, raw))
            self.assertTrue(mismatch(dict(good, blob=complete['blob']), failure, raw))
            self.assertTrue(mismatch(good, cases['complete_child_pass'][1], raw))

    def test_published(self):
        before = report('projection-replay-before')
        rows = samples(1473101)
        self.assertEqual(before['examples'], rows)
        self.assertEqual(before['inputs'], inputs(rows))
        names = {name for name, *_ in variants(rows[0])}
        self.assertEqual(len(names), 8)
        self.assertEqual(before['workers'].keys(), report('affine-filter')['workers'].keys())
        for key, result in before['workers'].items():
            if key in ('ada', 'cobol', 'lira', 'pascal', 'fortran', 'c'):
                self.assertEqual(result['groups']['filtered']['differences'], 10)
                self.assertEqual(result['groups']['rejected']['untested'], 10)
            elif key in ('dart', 'blood', 'zig', 'clever'):
                self.assertEqual(result['groups']['rejected']['differences'], 10)
            elif key == 'lua':
                self.assertEqual(result['matched'], 2)
            else:
                self.assertEqual(result['matched'], 10)

    def test_published_tails(self):
        before = report('projection-tails-before')
        self.assertEqual(before['workers'].keys(), report('projection-replay')['workers'].keys())
        self.assertEqual(before['examples'], samples(1473413))
        for key, result in before['workers'].items():
            self.assertEqual(result['matched'], 0 if key in ('lua', 'c', 'kotlin') else 10)
    def test_published_frames(self):
        before = report('projection-frames-before')
        self.assertEqual(before['examples'], samples(1473611))
        for key, result in before['workers'].items():
            self.assertEqual(result['matched'], 0 if key == 'c' else 10)
        for name, group in before['workers']['c']['groups'].items():
            trailing = name.removesuffix('_pass') in ('extra_byte', 'second_stream', 'bad_second')
            self.assertEqual(group['differences'], 10 if trailing else 0)
            self.assertEqual(group['untested'], 0)

    def test_repeated_searches_and_replays(self):
        schedules = [
            ('projection-replay', variants, (1473101, 1473217), 8, 111),
            ('projection-tails', tails, (1473413, 1473517), 6, 90),
            ('projection-frames', frames, (1473611, 1473721), 11, 143),
        ]
        all_rows, all_requests = set(), {}
        for family, generate, seeds, width, distinct in schedules:
            with self.subTest(family=family):
                rows, requests = set(), set()
                workers = report(family + '-before')['workers'].keys()
                self.assertEqual(workers, report('projection-replay-before')['workers'].keys())
                for seed, suffix in zip(seeds, ('', '-fresh')):
                    data = report(family + suffix)
                    histories = samples(seed)
                    self.assertEqual(data['seed'], seed)
                    self.assertEqual(data['examples'], histories)
                    self.assertEqual(data['inputs'], inputs(histories))
                    self.assertEqual(data['workers'].keys(), workers)
                    self.assertEqual({r['compressed'] for r in histories}, {False, True})
                    self.assertEqual({r['raw'] > 0 for r in histories}, {False, True})
                    self.assertTrue(any(r['accepted'] for r in histories))
                    for row in histories:
                        rows.add(row['digest'])
                        for name, req, expected, raw in probes(row, generate):
                            key = (tuple(sorted(req['program'].items())), req['blob'])
                            requests.add(key)
                            # Shared controls must agree across all schedules.
                            pair = expected, raw
                            self.assertEqual(all_requests.setdefault(key, pair), pair)
                            if name in ('excluded', 'rejected', 'short_child', 'bad_first',
                                        'missing_checksum', 'split_record'):
                                self.assertIsNone(expected)
                            else:
                                self.assertEqual(expected['choice_nodes'][0]['value'], row['raw'])
                                self.assertEqual(raw, tape(row['raw']))
                    groups = {name: dict(matched=10, differences=0, untested=0)
                              for name, *_ in generate(histories[0])}
                    self.assertEqual(len(groups), width)
                    for key, score in data['workers'].items():
                        self.assertEqual(score, dict(matched=10, groups=groups), key)
                self.assertEqual((len(rows), len(requests)), (19, distinct))
                all_rows.update(rows)
        self.assertEqual((len(all_rows), len(all_requests)), (55, 323))
