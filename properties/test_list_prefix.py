import hashlib
import json
from pathlib import Path
from unittest import TestCase

from list_prefix import SEED, canonical, examples, measure, probes
from mixed_campaign import payload
from pair_replay import body
from recheck import replay_difference

REPORTS = Path(__file__).parent / 'reports'


class ListPrefix(TestCase):
    def test_signed_byte_boundaries(self):
        for x, width in ((-129, 2), (-128, 1), (-32768, 2), (-32769, 3), (127, 1), (128, 2)):
            raw = payload(canonical((x,)))
            self.assertEqual(len(raw), 10 + width)
            self.assertEqual(raw, body([x]))

    def test_consumed_prefix_and_verdict_controls(self):
        cases = {name: (req, exp) for name, req, exp in probes([2, 3, 7], 2)}
        original, full = cases['full']
        _, prefix = cases['prefix']
        _, passing = cases['raised']
        self.assertEqual(prefix, cases['unused'][1])
        self.assertEqual(passing, cases['above'][1])
        self.assertEqual(prefix['trace'][0]['draws'], [[2, 3]])
        self.assertEqual(prefix['trace'][0]['choice_nodes'][0]['constraints']['max_value'], 6)
        self.assertEqual(payload(cases['empty'][1]['result']['blob']), bytes(4))
        # Echoing the input or reusing the original verdict must be detected.
        echo = dict(event=prefix['trace'][0], blob=original['blob'])
        self.assertEqual(replay_difference(prefix, echo)['category'], 'replay:tape')
        stale = dict(event=full['trace'][0], blob=full['result']['blob'])
        self.assertEqual(replay_difference(passing, stale)['category'], 'replay:event')

    def test_reports(self):
        workers = json.loads((REPORTS / 'recording-widths-suite.json').read_text())['workers']
        distinct = set()
        for sample in ('main', 'fresh'):
            seed = SEED if sample == 'main' else 8422399
            cases = examples() if sample == 'main' else examples(seed, 25, False)[1:]
            rows = [list(probes(**case)) for case in cases]
            self.assertEqual(len(rows), 24)
            for case in cases:
                xs = tuple(case['xs'])
                self.assertNotIn(xs, distinct)
                distinct.add(xs)
                self.assertLess(max(xs[:-1]), xs[-1])
                self.assertTrue(0 < case['cut'] < len(xs))
            digest = hashlib.sha256(json.dumps(rows, sort_keys=True).encode()).hexdigest()
            current = json.loads((REPORTS / f'list-prefix-{sample}.json').read_text())
            self.assertEqual((current['cases'], current['seed'], current['sha256']), (cases, seed, digest))
            self.assertEqual(current['workers'].keys(), workers.keys())
            self.assertEqual(measure('python -S ../implementations/python/worker.py', rows),
                             current['workers']['python'])
            names = {name for name, _, _ in rows[0]}
            self.assertEqual(len(names), 9)
            for worker, groups in current['workers'].items():
                self.assertEqual(groups.keys(), names)
                for name, counts in groups.items():
                    self.assertEqual(counts, dict(matched=48, different=0, untested=0), (worker, name))
        old = json.loads((REPORTS / 'list-prefix-before.json').read_text())
        main = json.loads((REPORTS / 'list-prefix-main.json').read_text())
        for field in ('cases', 'seed', 'sha256', 'hegeltest', 'libhegel'):
            self.assertEqual(old[field], main[field])
        self.assertEqual(old['workers'].keys(), workers.keys())
        scores = {}
        for key, groups in old['workers'].items():
            scores[key] = sum(g['matched'] for g in groups.values())
            for g in groups.values():
                self.assertEqual(g['matched'] + g['different'] + g['untested'], 48)
            for name in ('short', 'narrow', 'wrong-kind'):
                self.assertEqual(groups[name]['untested'], groups['full']['different'])
        self.assertEqual(scores['sbcl'], 72)
        self.assertEqual(sum(n == 432 for n in scores.values()), 32)
        self.assertEqual(sum(n == 0 for n in scores.values()), 9)

    def test_long_recording(self):
        from long_list_recording import witness
        run = witness()
        before, retry = [json.loads((REPORTS / f'long-list-recording{s}.json').read_text())
                         for s in ('', '-recheck')]
        final = json.loads((REPORTS / 'long-list-recording-final.json').read_text())
        self.assertEqual(final['workers'].keys(), before['workers'].keys())
        for report in before, retry, final:
            for key in ('program', 'seed', 'result'):
                self.assertEqual(report[key], run[key])
        self.assertEqual(before['workers'].keys(),
                         json.loads((REPORTS / 'list-prefix-main.json').read_text())['workers'].keys())
        self.assertEqual({k for k, v in before['workers'].items() if v['category'] == 'exact'},
                         {'rust', 'rust-adapted'})
        self.assertEqual(before['workers']['lira']['category'], 'replay:error')
        self.assertEqual(set(retry['workers']), {'dart', 'cobol', 'python', 'python-frontend'})
        for k, row in retry['workers'].items():
            self.assertEqual(before['workers'][k]['category'], 'replay:envelope')
            self.assertEqual(row, {'category': 'exact'})

    def test_reader_example(self):
        import re
        import sys
        from unittest.mock import patch
        from counted_replay import oracle_check
        with patch.object(sys, 'path', [str(REPORTS.parents[1] / 'docs'), *sys.path]):
            from build import receipt
        html = receipt()
        prices = [int(x) for x in re.findall(r'<li>(\d+)</li>', html)]
        self.assertEqual(prices, [2, 3, 7])
        saved = canonical(tuple(prices))
        for n in range(1, 4):
            total = sum(prices[:n])
            for limit in (5, 6):
                p = dict(kind='list', lo=0, hi=7, minimum=n, maximum=n, fail_at=limit)
                fail = total >= limit
                oracle_check(p, 0, saved, [prices[:n]] if fail else None)
                self.assertIn(f'<tr data-read="{n}" data-limit="{limit}"><td>{n}</td>'
                              f'<td>{total}</td><td>{limit}</td><td>{"Fail" if fail else "Pass"}</td>', html)

    def test_signed_list_controls(self):
        from signed_lists import campaign
        rows, probes_, _ = campaign(8423121, 'reduced')
        self.assertEqual(len(rows), 1)
        saved, raised, suffix = probes_[0][1]
        self.assertEqual(saved[1]['blob'], raised[1]['blob'])
        self.assertEqual(saved[2], suffix[2])
        self.assertNotEqual(saved[1]['blob'], suffix[1]['blob'])
        for _, req, expected in probes_[0][1]:
            self.assertEqual(len(expected['trace'][0]['choice_nodes']), 31)
            self.assertEqual(req['program']['minimum'], 31)
        event = saved[2]['trace'][0]
        for actual, expected, category in [
            (dict(event=event, blob=saved[1]['blob']), raised[2], 'replay:event'),
            (dict(event=event, blob=suffix[1]['blob']), saved[2], 'replay:tape'),
            (dict(event=event, blob=canonical(tuple(rows[0][1]))), saved[2], None),
        ]:
            diff = replay_difference(expected, actual, exact_blob=True)
            self.assertEqual(diff and diff['category'], category)
        from wide_replay import envelope
        raw = dict(event=event, blob=envelope(body(rows[0][1])))
        self.assertEqual(replay_difference(saved[2], raw, exact_blob=True)['category'], 'replay:envelope')

    def test_signed_reports(self):
        from collections import Counter
        from signed_lists import campaign
        early, initial, fixed, alternate = (json.loads((REPORTS / f'signed-lists{s}.json').read_text())
                                             for s in ('-before', '', '-recheck', '-alternate'))
        workers = json.loads((REPORTS / 'long-list-recording.json').read_text())['workers']
        seen = set()
        for seed, reports in [(8423121, (early, initial, fixed)), (8423129, (alternate,))]:
            rows, cases, digest = campaign(seed)
            self.assertEqual(len(rows), 57)
            self.assertEqual(len({tuple(xs) for _, xs, _ in rows}), len(rows))
            seen.update(tuple(xs) for _, xs, _ in rows)
            self.assertEqual({bits for g, _, bits in rows if g == 'generated'}, {8, 9, 15, 16, 17, 24, 32})
            small = rows[1][1]
            self.assertEqual([xs for g, xs, _ in rows if g == 'delete'],
                             [small[:i]+small[i+1:] for i in range(len(small))])
            for report in reports:
                self.assertEqual(report['seed'], seed)
                self.assertEqual(report['sha256'], digest)
                self.assertEqual(report['examples'], json.loads(json.dumps(rows)))
                if report is not early:
                    self.assertEqual(report['workers'].keys(), workers.keys())
                for groups in report['workers'].values():
                    self.assertEqual(set(groups), {'original', 'reduced', 'delete', 'generated'})
                    for group, checks in groups.items():
                        self.assertEqual(set(checks), {'saved', 'raised', 'suffix'})
                        for row in checks.values():
                            self.assertEqual(sum(row['counts'].values()), sum(g == group for g, _ in cases))
                            self.assertEqual(set(row.get('first', {})), set(row['counts']) - {'exact'})
                            for i in row.get('first', {}).values():
                                self.assertEqual(cases[i][0], group)
        self.assertEqual(len(seen), 80)  # Both campaigns start at the simplest list.
        self.assertEqual(len(early['workers']), 6)
        for key, groups in early['workers'].items():
            self.assertEqual(groups['generated']['saved']['first'], {'replay:envelope': 43})
            self.assertEqual(groups['delete']['saved']['counts'], {'exact': 31})
            self.assertEqual(initial['workers'][key], fixed['workers'][key])
        historical = json.loads((REPORTS / 'long-list-recording-final.json').read_text())
        for key, groups in fixed['workers'].items():
            self.assertEqual(groups['original']['saved']['counts'],
                             {historical['workers'][key]['category']: 1})
            for g in ('original', 'reduced', 'delete'):
                self.assertEqual(groups[g], alternate['workers'][key][g])
        def scores(report):
            return Counter(sum(c['counts'].get('exact', 0) for g in w.values() for c in g.values())
                           for w in report['workers'].values())
        self.assertEqual(scores(initial), {171: 20, 162: 19, 132: 2, 0: 1})
        self.assertEqual(scores(fixed), {171: 30, 162: 12})
        self.assertEqual(scores(alternate), {171: 30, 165: 12})

    def test_signed_prefix_mutations(self):
        from signed_prefix import probes as signed_probes
        items = {name: (req, exp) for name, req, exp in signed_probes([4, -3, 8], 8, 2)}
        complete, full = items['extended']
        _, restored = items['restore']
        _, cut = items['cut']
        _, outside = items['outside']
        self.assertEqual(len({req['blob'] for req, _ in items.values()}), 1)
        self.assertEqual(full['trace'][0]['draws'], [[4, -3, 8, -128]])
        self.assertEqual(restored['trace'][0]['draws'], [[4, -3, 8]])
        event = cut['trace'][0]
        self.assertEqual(event['draws'], [[4, -3]])
        self.assertEqual(event['verdict'], 'fail')
        self.assertEqual(outside['trace'][0]['verdict'], 'pass')
        self.assertEqual(payload(cut['result']['blob']), body([4, -3]))
        self.assertEqual(outside['result'], cut['result'])
        stale = dict(event=event, blob=cut['result']['blob'])
        self.assertEqual(replay_difference(outside, stale)['category'], 'replay:event')
        self.assertEqual(replay_difference(cut, dict(stale, blob=complete['blob']))['category'], 'replay:tape')
        nodes = full['trace'][0]['choice_nodes'][:2]
        stale_bounds = dict(stale, event=dict(event, choice_nodes=nodes))
        self.assertEqual(replay_difference(cut, stale_bounds)['category'], 'replay:event')

    def test_signed_battery(self):
        from signed_battery import battery
        from collections import Counter
        report = json.loads((REPORTS / 'signed-battery.json').read_text())
        manifest, cases = battery()
        for k, v in manifest.items():
            self.assertEqual(report[k], v)
        prior = json.loads((REPORTS / 'signed-prefix-before.json').read_text())
        batches = report['signed_batches']
        self.assertEqual(batches['prefix-8423121']['sha256'], prior['sha256'])
        self.assertEqual(set(prior['workers']), {'blood', 'clever'})
        for groups in prior['workers'].values():
            self.assertEqual(groups['generated']['cut']['first'], {'replay:envelope': 41})
            self.assertEqual(groups['generated']['outside']['first'], {'replay:envelope': 41})
            self.assertEqual(groups['generated']['extended']['counts'], {'exact': 24})
        _, xs, _, cut = prior['examples'][41]
        self.assertEqual((len(xs), cut), (92, 50))
        self.assertEqual(report['reduced'], xs[:4]+xs[18:50])
        reduced = canonical(tuple(report['reduced']))
        for path in ('blood/list_replay_tests.blood', 'clever/worker.clvr'):
            self.assertIn(reduced, (REPORTS.parents[1] / 'implementations' / path).read_text())
        for seed, suffix in [(8423121, 'recheck'), (8423129, 'alternate')]:
            old = json.loads((REPORTS / f'signed-lists-{suffix}.json').read_text())
            self.assertEqual(old['sha256'], batches[f'signed-{seed}']['sha256'])
            self.assertEqual(old['workers'].keys(), report['workers'].keys())
            cuts = batches[f'prefix-{seed}']['cuts']
            self.assertIn(0, cuts)
            self.assertGreater(len(set(cuts)), 25)
        counts = Counter((group, change) for group, checks in cases for change, _, _ in checks)
        self.assertEqual(sum(counts.values()), 802)
        for key, groups in report['workers'].items():
            actual = {(group, change): row['counts'] for group, checks in groups.items()
                      for change, row in checks.items()}
            self.assertEqual(actual, {pair: {'exact': n} for pair, n in counts.items()}, key)

    def test_variable_marker_controls(self):
        from variable_markers import probes
        cases = {name: (req, exp) for name, req, exp in probes(1, 3, 128, [2, 3, 4], 1)}
        stop = cases['stop'][1]
        event = stop['trace'][0]
        self.assertEqual(event['draws'], [[2]])
        self.assertEqual(cases['resume'][1]['trace'][0]['draws'], [[2, 3]])
        self.assertEqual(cases['outside'][1]['trace'][0]['verdict'], 'pass')
        for change in ('missing', 'kind', 'element'):
            self.assertIsNone(cases[change][1])
        stale = dict(event=event, blob=cases['stop'][0]['blob'])
        self.assertEqual(replay_difference(stop, stale)['category'], 'replay:tape')
        nodes = event['choice_nodes']
        self.assertEqual([n['was_forced'] for n in nodes], [True, False, False])
        bad = dict(event=dict(event, choice_nodes=[dict(nodes[0], was_forced=False), *nodes[1:]]),
                   blob=stop['result']['blob'])
        self.assertEqual(replay_difference(stop, bad)['category'], 'replay:event')

    def test_variable_marker_reports(self):
        from collections import Counter
        import marker_sizes
        import variable_markers

        def report(name):
            return json.loads((REPORTS / (name + '.json')).read_text())

        paths = report('signed-battery')['workers'].keys()
        old = report('list-markers-after')
        expanded = report('list-markers-expanded')
        for k in ('cases', 'program'):
            self.assertEqual(expanded[k], old[k])
        self.assertEqual(expanded['workers'], {k: dict(matched=21, errors={}) for k in paths})
        for k, v in old['workers'].items():
            self.assertEqual(expanded['workers'][k], v)
        fixed = report('variable-markers-fixed')
        self.assertEqual(fixed['sha256'], report('list-prefix-main')['sha256'])
        self.assertEqual(len(fixed['workers']), 10)
        for key, groups in fixed['workers'].items():
            self.assertEqual(groups, report('list-prefix-main')['workers'][key])
        retry = {'racket', 'python', 'python-frontend', 'sbcl', 'prolog', 'logtalk'}
        for seed, suffix in [(8423141, ''), (8423149, '-fresh')]:
            examples, cases, digest = variable_markers.campaign(seed)
            counts = Counter(name for checks in cases for name, _, _ in checks)
            self.assertEqual(len(counts), 9)
            self.assertEqual(set(counts.values()), {48})
            for end, keys in [('', paths), ('-recheck', retry)]:
                d = report('variable-markers' + suffix + end)
                self.assertEqual((d['seed'], d['examples'], d['sha256']), (seed, examples, digest))
                self.assertEqual(d['workers'].keys(), keys)
                for row in d['workers'].values():
                    self.assertEqual(row, {k: dict(matched=n, different=0, untested=0)
                                           for k, n in counts.items()})
            if not suffix:
                for end in ('-before', '-initial'):
                    self.assertEqual(report('variable-markers'+end)['sha256'], digest)
        cases, digest = marker_sizes.campaign()
        for end, keys in [('', paths), ('-recheck', retry)]:
            d = report('marker-sizes' + end)
            self.assertEqual(d['sha256'], digest)
            self.assertEqual(d['workers'].keys(), keys)
            for row in d['workers'].values():
                self.assertEqual(row.keys(), {name for name, _ in cases})
                for cell in row.values():
                    self.assertEqual(cell.keys(), {'full', 'shorter'})
            totals = Counter(v for row in d['workers'].values() for g in row.values() for v in g.values())
            self.assertEqual(totals, {'exact': 96} if end else
                             {'exact': 513, 'replay:envelope': 127, 'replay:error': 32})

    def test_marker_capacity_controls(self):
        from marker_sizes import battery
        cases, hashes = battery()

        def report(name):
            return json.loads((REPORTS / (name + '.json')).read_text())

        for name, label in [('marker-sizes', 'size'), ('marker-count', '8423151'),
                            ('marker-count-before', '8423151'), ('marker-reduced-before', 'reduced')]:
            self.assertEqual(hashes[label], report(name)['sha256'])
        self.assertNotEqual(hashes['8423151'], hashes['8423159'])
        before = report('marker-reduced-before')['workers']
        for key, limit in [('zig', 66), ('cobol', 96), ('lira', 96)]:
            self.assertEqual(before[key], {str(n): {'full': 'exact' if n <= limit else 'replay:error'}
                                           for n in (66, 67, 96, 97)})
        expected = {}
        for name, checks in cases:
            expected[name] = {change: 'exact' for change, _, _ in checks}
            if len(checks) != 4:
                continue
            count, size = map(int, name.split('/')[1].split('-'))
            self.assertEqual(len({req['blob'] for _, req, _ in checks}), 1)
            self.assertEqual(len(payload(checks[0][1]['blob'])), size)
            full, shorter, required, outside = [exp['trace'][0] for _, _, exp in checks]
            self.assertEqual(len(full['choice_nodes']), 2*count+1)
            self.assertEqual(shorter['draws'], [full['draws'][0][:-1]])
            self.assertEqual(required['draws'], shorter['draws'])
            self.assertEqual(sum(n['was_forced'] for n in required['choice_nodes']), count-1)
            self.assertEqual(outside, dict(required, verdict='pass'))
            for stale in [shorter, outside]:
                wrong = dict(event=stale, blob=checks[2][2]['result']['blob'])
                self.assertEqual(replay_difference(checks[2][2], wrong)['category'], 'replay:event')
        self.assertEqual(sum(map(len, expected.values())), 92)
        current = report('marker-battery')
        self.assertEqual(current['sha256'], hashes)
        self.assertEqual(current['workers'].keys(), report('marker-sizes')['workers'].keys())
        for key, row in current['workers'].items():
            self.assertEqual({g: v.keys() for g, v in row.items()}, {g: v.keys() for g, v in expected.items()})
            self.assertEqual(row['reduced/67']['full'], 'exact')
            self.assertEqual(row['reduced/97']['full'], 'exact')
            if key in ('zig', 'cobol', 'lira', 'clojure', 'clojure-adapted',
                       'ruby', 'ruby-meganemura-adapted', 'julia'):
                self.assertEqual(row, expected, key)
        from collections import Counter
        counts = Counter(v for row in current['workers'].values() for pair in row.values() for v in pair.values())
        self.assertEqual(counts, {'exact': 2528, 'replay:envelope': 1336})
        for name, label in [('marker-count', '8423151'), ('marker-count-before', '8423151'),
                            ('marker-sizes', 'size'), ('marker-sizes-recheck', 'size')]:
            for key, prior in report(name)['workers'].items():
                for group, changes in prior.items():
                    for change, result in changes.items():
                        if result == 'exact':
                            self.assertEqual(current['workers'][key][label+'/'+group][change], 'exact',
                                             (key, label, group, change))

    def test_recorded_match_distances(self):
        from marker_distances import distances
        from marker_sizes import battery
        from collections import Counter
        cases, hashes = battery(extended=True)
        prior = json.loads((REPORTS / 'marker-battery.json').read_text())
        before = json.loads((REPORTS / 'marker-distance-before.json').read_text())
        latest = json.loads((REPORTS / 'marker-extended.json').read_text())
        self.assertEqual(latest['sha256'], hashes)
        self.assertEqual(hashes['8423161'], before['sha256'])
        self.assertNotEqual(hashes['8423161'], hashes['8423169'])
        self.assertEqual(latest['workers'].keys(), prior['workers'].keys())
        self.assertEqual(len(cases), len(dict(cases)))
        self.assertEqual(sum(len(checks) for _, checks in cases), 164)
        exercised = Counter()
        for key, checks in cases:
            batch, name = key.split('/')
            if batch in prior['sha256']:
                self.assertEqual(hashes[batch], prior['sha256'][batch])
                continue
            distance = int(name.split('-')[1])
            exercised[batch, distance] += 1
            full, cut, outside = [exp for _, _, exp in checks]
            self.assertEqual(len({req['blob'] for _, req, _ in checks}), 1)
            blob = full['result']['blob']
            self.assertIn(distance, set(distances(blob)))
            self.assertNotIn(distance, set(distances(cut['result']['blob'])))
            xs, = full['trace'][0]['draws']
            self.assertEqual(xs[:4], xs[-4:])
            self.assertEqual(cut['trace'][0]['draws'], [xs[:-4]])
            self.assertEqual(outside['trace'][0], dict(full['trace'][0], verdict='pass'))
            stale = dict(event=cut['trace'][0], blob=blob)
            self.assertEqual(replay_difference(cut, stale)['category'], 'replay:tape')
        self.assertEqual(exercised, {(seed, d): 3 for seed in ('8423161', '8423169')
                                     for d in (1023, 1024, 1025, 1404)})
        for key, row in latest['workers'].items():
            self.assertEqual({g: set(c) for g, c in row.items()},
                             {g: {change for change, _, _ in checks} for g, checks in cases})
            for group, changes in prior['workers'][key].items():
                for change, previous in changes.items():
                    if previous == 'exact':
                        self.assertEqual(row[group][change], 'exact', (key, group, change))
        unresolved = {'haskell', 'lean', 'nassersala', 'semantical', 'blood', 'odin', 'nim', 'v',
                      'clever', 'smalltalk'}
        kinds = {key: {v for changes in row.values() for v in changes.values()}
                 for key, row in latest['workers'].items()}
        self.assertEqual({k for k, v in kinds.items() if v != {'exact'}}, unresolved)
        for k in unresolved:
            self.assertEqual(kinds[k], {'exact', 'replay:envelope'})
        self.assertEqual(Counter(v for row in latest['workers'].values()
                                 for pair in row.values() for v in pair.values()),
                         {'exact': 5794, 'replay:envelope': 1094})

    def test_same_number_three_encodings(self):
        prefix = int.from_bytes(bytes([0, 1])*5, 'little')
        x = prefix + (prefix << 8032) + (1 << 8112)
        rust = canonical((x,))
        self.assertEqual(len(payload(rust)), 1025)
        self.assertEqual(rust, 'AXic7dOxDQAACAJBiZ3772orFUOYPxI2eJXNtl8ZgM/Sug4nCgER')
        event = dict(draws=[x], phase='final', verdict='fail')
        expected = dict(trace=[event], result=dict(blob=rust))
        for alternate in ('AXicY2QAAq7vzECSEQ5HwSgYBcMZwPM6IwAnCgER',
                          'AXicY2RgYGDg+s7MwMDACIejYBSMguEM4HmdEQAnCgER'):
            response = dict(event=event, blob=alternate)
            self.assertIsNone(replay_difference(expected, response))
            self.assertEqual(replay_difference(expected, response, exact_blob=True)['category'],
                             'replay:envelope')

    def test_replay_uses_actual_saved_recording(self):
        from marker_chain import chain, compare
        from wide_replay import envelope

        steps = chain([-2, 3, 7, -4]*24, [-2, 3, 7, -4], False)
        row = [('example', steps)]
        sent = []

        def alternate(request):
            index = len(sent)
            sent.append(request)
            name, _, result = steps[index]
            if name == 'missing':
                return {'error': 'missing integer'}
            blob = result['result']['blob']
            if name == 'restore':
                blob = envelope(payload(blob), False)
            return dict(event=result['trace'][0], blob=blob)

        report = compare(row, alternate)
        self.assertEqual(report['first'], {'replay:envelope': ['example', 'restore']})
        self.assertNotEqual(sent[1]['blob'], steps[1][1]['blob'])
        self.assertEqual(payload(sent[1]['blob']), payload(steps[1][1]['blob']))
        self.assertEqual(sent[0], sent[-1])
        self.assertEqual(sent[4]['blob'], sent[5]['blob'])
        self.assertNotEqual(sent[0]['blob'], sent[4]['blob'])
        self.assertEqual(steps[1][2]['trace'][0]['draws'], steps[2][2]['trace'][0]['draws'])
        self.assertTrue(steps[1][2]['trace'][0]['choice_nodes'][-1]['was_forced'])
        self.assertFalse(steps[2][2]['trace'][0]['choice_nodes'][-1]['was_forced'])

        sent.clear()
        def accept_missing(request):
            answer = alternate(request)
            return {} if 'error' in answer else answer

        self.assertEqual(compare(row, accept_missing)['counts']['missing'], {'accepted-missing': 1})
        failed = compare(row, lambda req: {'error': 'unsupported'})
        self.assertEqual(failed['counts']['missing'], {'untested': 1})
        self.assertEqual(failed['counts']['restart'], {'replay:error': 1})

    def test_marker_chain_reports(self):
        from marker_chain import campaign

        def report(name):
            return json.loads((REPORTS / (name + '.json')).read_text())

        original = report('marker-extended')
        current = report('marker-recheck')
        self.assertEqual(current['sha256'], original['sha256'])
        self.assertEqual(current['workers'].keys(), original['workers'].keys())
        for key, prior in original['workers'].items():
            self.assertEqual(current['workers'][key], {group: dict.fromkeys(pair, 'exact')
                                                       for group, pair in prior.items()}, key)

        before, after = report('marker-chain-before'), report('marker-chain')
        cases, digest = campaign(8423171)
        self.assertEqual(len(cases), 12)
        self.assertEqual(len({case for case, _ in cases}), 12)
        self.assertEqual({d['seed'] for d in (before, after)}, {8423171})
        self.assertEqual({d['sha256'] for d in (before, after)}, {digest})
        self.assertEqual(sum(g.get('replay:envelope', 0)
                             for g in before['workers']['lean']['counts'].values()), 30)
        names = ['restore', 'cut', 'reopen', 'one', 'reopen-one', 'missing', 'restart']
        for _, steps in cases:
            self.assertEqual([name for name, _, _ in steps], names)
        self.assertEqual(after['workers'].keys(), current['workers'].keys())
        for key, row in after['workers'].items():
            self.assertEqual(row, dict(counts={name: {'exact': 12} for name in names}, first={}), key)

    def test_affine_history(self):
        from affine_history import campaign, compare
        from copy import deepcopy

        def read(suffix):
            return json.loads((REPORTS / ('affine-history' + suffix + '.json')).read_text())

        before = read('-before')
        self.assertEqual(before['sha256'], read('')['sha256'])
        for suffix, seed in [('', 8423181), ('-fresh', 8423189)]:
            report = read(suffix)
            rows, cases, digest = campaign(seed)
            self.assertEqual(report['seed'], seed)
            self.assertEqual(report['sha256'], digest)
            self.assertEqual(report['examples'], [list(row) for row in rows])
            self.assertEqual(report['workers'].keys(), before['workers'].keys())
            self.assertEqual(len(cases), 17)
            for row in report['workers'].values():
                self.assertEqual(set(row), {'raw', 'short', 'mapped', 'replay', 'repair'})
                for group in row.values():
                    self.assertEqual(sum(group['counts'].values()), len(cases))
                    self.assertEqual('first' in group, group['counts'].get('exact') != len(cases))
            self.assertTrue(all(group['counts'] == {'exact': 17}
                                for group in report['workers']['smalltalk'].values()))
            raw, short, mapped, replay, repair = [run for _, _, run in cases[0]]
            self.assertEqual(mapped['result']['draws'], [-13])
            self.assertEqual(raw['result']['draws'], [10])
            for field, replacement in [('accepted', False), ('draws', [10])]:
                wrong = deepcopy(mapped)
                event = next(e for e in wrong['trace'] if e.get('accepted'))
                event[field] = replacement
                self.assertEqual(compare(mapped, wrong)['category'], 'shrink:.' + field)
            stale = dict(event=replay['trace'][0], blob=replay['result']['blob'])
            self.assertIsNone(replay_difference(replay, stale, exact_blob=True))
            self.assertIsNotNone(replay_difference(repair, stale, exact_blob=True))

    def test_pharo_survey(self):
        report = json.loads((REPORTS / 'pharo-survey-recheck.json').read_text())
        original = json.loads((REPORTS / report['source']).read_text())['batches']
        self.assertEqual(list(report['results']), [batch['family'] for batch in original])
        self.assertEqual(len(original), 117)
        for batch in original:
            counts = report['results'][batch['family']]
            self.assertEqual(sum(counts.values()), len(batch['inputs']))
            self.assertGreaterEqual(counts.get('exact', 0), batch['cases'] - batch['failures'])
        for name in ('filter', 'filter-boundaries', 'sum-min-two', 'sum-continuation'):
            self.assertEqual(report['results'][name], {'exact': 12})
        for seed in (8423183, 8423190):
            core = json.loads((REPORTS / f'pharo-core-{seed}.json').read_text())['batches']
            self.assertEqual(len(core), 44)
            for old, new in zip(original, core):
                self.assertEqual(new['family'], old['family'])
                self.assertEqual(new['failures'], 0)
                if seed == 8423183:
                    self.assertEqual(new['inputs'], old['inputs'])

    def test_pair_windows(self):
        from copy import deepcopy
        from conformance import compare
        from pair_windows import campaign

        def read(suffix):
            return json.loads((REPORTS / ('pair-windows' + suffix + '.json')).read_text())

        before = read('-before')
        self.assertEqual(before['sha256'], read('')['sha256'])
        self.assertEqual(before['workers']['smalltalk']['narrow']['counts'], {'worker': 13})
        keys = json.loads((REPORTS / 'affine-history.json').read_text())['workers'].keys()
        for suffix, seed in [('', 8423191), ('-fresh', 8423192)]:
            report = read(suffix)
            rows, cases, digest = campaign(seed)
            self.assertEqual(report['seed'], seed)
            self.assertEqual(report['sha256'], digest)
            self.assertEqual(report['examples'], [list(row) for row in rows])
            self.assertEqual(report['workers'].keys(), keys)
            self.assertTrue(any(start > hi for _, hi, start, _, _ in rows))
            self.assertTrue(any(start < hi for _, hi, start, _, _ in rows))
            stages = ('wide', 'short', 'narrow', 'reopen', 'raise')
            for key, row in report['workers'].items():
                self.assertEqual(tuple(row), stages)
                for group in row.values():
                    self.assertEqual(sum(group['counts'].values()), 13)
                    self.assertEqual('first' in group, group['counts'].get('exact') != 13)
                    if key == 'smalltalk':
                        self.assertEqual(group['counts'], {'exact': 13})
            wide, short, narrow, reopen, raised = [run for _, _, run in cases[0]]
            self.assertEqual(short['trace'][4]['draws'], [[6, 7]])
            self.assertEqual(narrow['trace'][5]['draws'], [[8, 3]])
            self.assertEqual(wide['result'], narrow['result'])
            self.assertEqual(wide['result']['draws'], [[1, 9]])
            self.assertEqual(compare(narrow, wide)['call'], 4)
            for run, path in [(wide, [[3, 7], [1, 9]]), (narrow, [[3, 8], [2, 8], [1, 9]])]:
                self.assertEqual([e['draws'][0] for e in run['trace'] if e.get('accepted')], path)
                wrong = deepcopy(run)
                next(e for e in wrong['trace'] if e.get('accepted'))['accepted'] = False
                self.assertEqual(compare(run, wrong)['category'], 'shrink:.accepted')
            stale = dict(event=reopen['trace'][0], blob=reopen['result']['blob'])
            self.assertIsNone(replay_difference(reopen, stale, exact_blob=True))
            self.assertIsNotNone(replay_difference(raised, stale, exact_blob=True))

    def test_pharo_pair_evidence(self):
        def read(name):
            return json.loads((REPORTS / (name + '.json')).read_text())

        survey = read('pharo-survey-pairs')
        source = (REPORTS / survey['source']).read_bytes()
        self.assertEqual(hashlib.sha256(source).hexdigest(), survey['sha256'])
        prior = read('pharo-survey-recheck')['results']
        self.assertEqual(survey['results'].keys(), prior.keys())
        for batch in json.loads(source)['batches']:
            family = batch['family']
            row = survey['results'][family]
            self.assertEqual(sum(row['counts'].values()), len(batch['inputs']))
            self.assertEqual(row['first'].keys(), row['counts'].keys() - {'exact'})
            self.assertGreaterEqual(row['counts'].get('exact', 0), prior[family].get('exact', 0))
            if family.startswith('fixed-pair-') or family == 'character-filters':
                self.assertEqual(row['counts'], {'exact': 12})
        history = read('pharo-pairs-matrix')
        replay = read('pharo-pairs-strict')
        old = read('new-pair-order-matrix')['sources']
        self.assertEqual(history['sources'].keys(), old.keys())
        offset = 0
        for name, spec in history['sources'].items():
            self.assertEqual(spec, dict(old[name], start=offset))
            offset += spec['count']
        self.assertEqual(offset, 605)
        self.assertEqual(history['revision'], replay['revision'])
        self.assertTrue(replay['exact_blob'])
        for name, spec in history['sources'].items():
            self.assertEqual(spec['sha256'], hashlib.sha256((REPORTS / name).read_bytes()).hexdigest())
            self.assertEqual(spec['sha256'], replay['sources'][name])
            self.assertEqual(history['workers']['smalltalk'][name]['matched'], spec['count'])
        self.assertEqual(replay['workers']['smalltalk'], dict(replays=337, changed=337, skipped=268))

    def test_count_chain_mutations(self):
        from copy import deepcopy
        from count_chain import chain
        from marker_chain import compare
        from mixed_campaign import payload

        xs = [2, 1, 5]
        steps = chain(xs)
        self.assertEqual(payload(steps[0][1]['blob']), body(xs + [10]))
        self.assertEqual(payload(steps[2][1]['blob']), body(xs))
        self.assertEqual(payload(steps[5][1]['blob']), body(xs[:-1]))
        self.assertEqual(steps[6][1]['blob'], steps[0][1]['blob'])

        def trial(stage):
            requests = iter(steps)

            def send(req):
                name, expected, target = next(requests)
                while expected != req and name != "restart":
                    name, expected, target = next(requests)
                self.assertEqual(req, expected)
                if not target:
                    return {} if name == stage else {'error': 'invalid tape'}
                event = deepcopy(target['trace'][0])
                blob = target['result']['blob']
                if name == stage:
                    if name == 'sized':
                        event['choice_nodes'][-1]['constraints']['max_value'] = 10
                    if name == 'raise':
                        event['verdict'] = 'fail'
                    if name == 'cut':
                        blob = req['blob']
                return dict(event=event, blob=blob)

            return compare([(xs, steps)], send)['counts']

        self.assertEqual(trial(None), {name: {'exact': 1} for name, _, _ in steps})
        for name in ('missing', 'narrow'):
            self.assertNotIn('exact', trial(name)[name])
        for name in ('sized', 'raise', 'cut'):
            counts = trial(name)
            self.assertNotIn('exact', counts[name])
            self.assertEqual(counts['missing'], {'untested': 1})
            self.assertEqual(counts['restart'], {'exact': 1})

    def test_count_chain_reports(self):
        from count_chain import campaign

        def read(name):
            return json.loads((REPORTS / (name + '.json')).read_text())

        keys = read('marker-chain')['workers'].keys()
        distinct = set()
        for seed, suffix in [(8423201, ''), (8423204, '-fresh')]:
            rows, digest = campaign(seed)
            distinct.update(tuple(xs) for xs, _ in rows)
            self.assertEqual(len(rows), 16)
            before = read('count-chain' + suffix + '-initial')
            after = read('count-chain' + suffix)
            for report in (before, after):
                self.assertEqual(report['sha256'], digest)
                self.assertEqual(report['seed'], seed)
                self.assertEqual(report['workers'].keys(), keys)
            if not suffix:
                old = read('count-chain-before')
                self.assertEqual(old['sha256'], digest)
                self.assertEqual(old['workers']['smalltalk']['counts']['plain'], {'untested': 16})
            for worker, row in after['workers'].items():
                previous = before['workers'][worker]
                if worker in ('java', 'typescript'):
                    self.assertGreater(previous['counts']['sized']['replay:error'], 0)
                else:
                    self.assertEqual(row, previous)
                self.assertEqual(list(row['counts']), [step for step, _, _ in rows[0][1]])
                for counts in row['counts'].values():
                    self.assertEqual(sum(counts.values()), 16)
                    if worker in ('smalltalk', 'java', 'typescript'):
                        self.assertEqual(counts, {'exact': 16})
        self.assertEqual(len(distinct), 30)
        bound = read('count-bound')
        for worker, maximum in [('rust', 66), ('lean', 1025)]:
            finding, = bound['workers'][worker]['findings']
            self.assertEqual(finding['reduced']['program']['hi'], maximum)
            self.assertEqual(finding['difference']['category'], 'replay:error')

    def test_pharo_counted_and_stream_evidence(self):
        def read(name):
            return json.loads((REPORTS / (name + '.json')).read_text())

        survey = read('pharo-survey-streams')
        source = (REPORTS / survey['source']).read_bytes()
        self.assertEqual(hashlib.sha256(source).hexdigest(), survey['sha256'])
        self.assertEqual(survey['results'], {batch['family']: dict(counts={'exact': len(batch['inputs'])},
                                                                  first={})
                                             for batch in json.loads(source)['batches']})
        for name, n in [('counted', 192), ('count-minima', 120), ('count-shrink', 120),
                        ('streams', 128), ('streams-more', 128), ('clone-pairs', 192), ('siblings', 160)]:
            batches = read('pharo-' + name)['batches']
            self.assertEqual(sum(len(b['inputs']) for b in batches), n)
            self.assertFalse(any(b['failures'] for b in batches))
        for name, n in [('streams', 164), ('children', 250), ('counted', 128), ('counted-shrunk', 64)]:
            report = read('pharo-' + name + '-strict')
            for path, digest in report['sources'].items():
                self.assertEqual(hashlib.sha256((REPORTS / path).read_bytes()).hexdigest(), digest)
            result = report['workers']['smalltalk']
            if name.startswith('counted'):
                self.assertEqual(result['original'], n)
                self.assertEqual(result['fixed'], n)
                self.assertEqual(result['removed-regression'], 3)
            else:
                self.assertTrue(report['exact_blob'])
                self.assertEqual(result['replays'], n)
                self.assertEqual(result['changed'], n)

    def test_count_limits_mutations(self):
        from copy import deepcopy
        from count_limits import chain
        from marker_chain import compare

        steps = chain(67, [2, 1, 33])
        self.assertEqual([r['program']['hi'] for _, r, _ in steps[:6]], [67, 67, 66, 67, 65, 65])
        self.assertEqual(payload(steps[-1][1]['blob']), body([2, 1]))
        rows = [(67, steps)]
        unsupported = compare(rows, lambda req: {'error': 'unsupported'})['counts']
        for step in ('missing', 'narrow'):
            self.assertEqual(unsupported[step], {'untested': 1})

        def trial(change):
            queue = iter(deepcopy(steps))

            def send(req):
                name, expected, target = next(queue)
                while req != expected and name != 'restart':
                    name, expected, target = next(queue)
                self.assertEqual(req, expected)
                if target is None:
                    return {} if name == change else {'error': 'invalid recording'}
                event = target['trace'][0]
                blob = target['result']['blob']
                if change == name == 'share':
                    event['choice_nodes'][-1]['constraints']['max_value'] = 67
                if change == name == 'restore':
                    blob = req['blob']
                return dict(event=event, blob=blob)

            return compare(rows, send)['counts']

        self.assertEqual(trial(None), {name: {'exact': 1} for name, _, _ in steps})
        for change in ('restore', 'share', 'missing', 'narrow'):
            self.assertNotIn('exact', trial(change)[change])

    def test_count_limits_reports(self):
        import count_chain
        import count_limits

        def read(name):
            return json.loads((REPORTS / (name + '.json')).read_text())

        old, new = [read('count-bound-' + s) for s in ('initial', 'current')]
        self.assertEqual(old['seed'], new['seed'])
        repaired = old['workers'].keys()
        self.assertEqual(len(repaired), 14)
        self.assertEqual(new['workers'].keys(), repaired)
        for key, previous in old['workers'].items():
            finding, = previous['findings']
            limit = 1025 if key in ('lean', 'odin', 'semantical', 'nassersala') else 66
            self.assertEqual(finding['reduced']['program']['hi'], limit)
            current = new['workers'][key]
            self.assertEqual(previous['inputs'], current['inputs'])
            self.assertEqual(len(current['inputs']), 16)
            self.assertEqual((current['failures'], current['findings']), (0, []))
        for name, source in [('strict', 'counted'), ('shrunk-strict', 'counted-shrunk')]:
            checked = read('wide-count-' + name)
            self.assertEqual(checked['workers'].keys(), repaired)
            for path, digest in checked['sources'].items():
                self.assertEqual(hashlib.sha256((REPORTS / path).read_bytes()).hexdigest(), digest)
            expected = read('pharo-' + source + '-strict')['workers']['smalltalk']
            for result in checked['workers'].values():
                self.assertEqual(result, expected)

        distinct = set()
        for suffix, first, second in [('', 8423201, 8423211), ('-fresh', 8423204, 8423212)]:
            previous = read('count-chain' + suffix)
            for module, stem, seed in [(count_chain, 'count-chain-wide', first),
                                       (count_limits, 'count-limits', second)]:
                rows, digest = module.campaign(seed)
                report = read(stem + suffix)
                self.assertEqual((report['seed'], report['sha256']), (seed, digest))
                self.assertEqual(report['workers'].keys(), previous['workers'].keys())
                if module is count_limits:
                    distinct.update((hi, tuple(xs)) for (hi, xs), _ in rows)
                else:
                    self.assertEqual(previous['sha256'], digest)
                exact = set()
                for key, result in report['workers'].items():
                    if module is count_chain and key not in repaired:
                        self.assertEqual(result, previous['workers'][key])
                    self.assertEqual(list(result['counts']), [s for s, _, _ in rows[0][1]])
                    for counts in result['counts'].values():
                        self.assertEqual(sum(counts.values()), len(rows))
                    if all(c == {'exact': len(rows)} for c in result['counts'].values()):
                        exact.add(key)
                self.assertEqual(report['workers'].keys() - exact,
                                 {'ada', 'cobol', 'dart', 'fortran', 'lira', 'logtalk', 'pascal', 'prolog'})
        self.assertEqual(len(distinct), 34)

    def test_edited_count_controls(self):
        from copy import deepcopy
        from count_edit import chain
        from marker_chain import compare

        steps = chain(10, [2, 1, 5, 0])
        self.assertEqual(payload(steps[0][1]['blob']), body([2, 1, 5, 0]))
        self.assertEqual(payload(steps[1][1]['blob']), body([2, 1, 5]))
        self.assertEqual(payload(steps[2][1]['blob']), body([3, 1, 5, 0]))
        self.assertEqual([target['trace'][0]['verdict'] for _, _, target in steps[:-1]],
                         ['fail', 'pass', 'pass', 'fail', 'fail'])
        with self.assertRaises(ValueError):
            chain(10, [2, 1, 2, 5])

        def trial(change):
            queue = iter(deepcopy(steps))

            def send(req):
                name, expected, target = next(queue)
                self.assertEqual(req, expected)
                if target is None:
                    return {} if change == name else {'error': 'outside share'}
                event = target['trace'][0]
                if name == change == 'extend':
                    event['verdict'] = 'pass'
                if name == change == 'fit':
                    event['choice_nodes'][1]['constraints']['max_value'] = 10
                return dict(event=event, blob=target['result']['blob'])

            return compare([(10, steps)], send)['counts']

        self.assertEqual(trial(None), {name: {'exact': 1} for name, _, _ in steps})
        for step in ('fit', 'extend'):
            result = trial(step)
            self.assertNotIn('exact', result[step])
            self.assertEqual(result['share'], {'untested': 1})
        self.assertNotIn('exact', trial('share')['share'])

    def test_counted_eight_reports(self):
        import count_edit
        from count_capacity import COUNTS, example

        def read(name):
            return json.loads((REPORTS / (name + '.json')).read_text())

        limits = dict(lira=127, cobol=128, ada=254, fortran=254, prolog=254,
                      logtalk=254, dart=1024, pascal=1024)
        distinct = set()
        for suffix, seed in [('', 8423221), ('-fresh', 8423222)]:
            for stem, old, size in [('count-chain', 'count-chain-wide', 16),
                                    ('count-limits', 'count-limits', 20)]:
                previous = read(old + suffix)
                updated = read(stem + '-eight' + suffix)
                for field in ('seed', 'hegeltest', 'libhegel', 'sha256'):
                    self.assertEqual(updated[field], previous[field])
                self.assertEqual(updated['workers'].keys(), limits.keys())
                for key, row in updated['workers'].items():
                    self.assertEqual(row['counts'], {step: {'exact': size}
                                     for step in previous['workers'][key]['counts']})
            rows, digest = count_edit.campaign(seed)
            distinct.update((hi, tuple(xs)) for (hi, xs), _ in rows)
            report = read('count-edit' + suffix)
            self.assertEqual((report['seed'], report['sha256']), (seed, digest))
            self.assertEqual(report['workers'].keys(), read('count-chain')['workers'].keys())
            for row in report['workers'].values():
                self.assertEqual(row['counts'], {s: {'exact': 16} for s, _, _ in rows[0][1]})
        self.assertEqual(len(distinct), 28)

        for suffix in ('', '-shrunk'):
            checked = read('count-eight' + suffix + '-strict')
            self.assertEqual(checked['workers'].keys(), limits.keys())
            for path, digest in checked['sources'].items():
                self.assertEqual(hashlib.sha256((REPORTS / path).read_bytes()).hexdigest(), digest)
            expected = read('pharo-counted' + suffix + '-strict')['workers']['smalltalk']
            expected.pop('history', None)
            for counts in checked['workers'].values():
                self.assertEqual(counts, expected)
        removed = read('count-edit-removed-before')['cases']
        for original, case in zip(read('removed-predicate-before')['cases'][1:], removed, strict=True):
            self.assertEqual(original['request'], case['request'])
            self.assertEqual(case['responses'].keys(), limits.keys() - {'prolog', 'logtalk'})
            for reply in case['responses'].values():
                self.assertEqual(reply['event']['verdict'], 'pass')

        requests = [example(n)[0] for n in COUNTS]
        for suffix in ('', '-current'):
            report = read('count-capacity' + suffix)
            self.assertEqual(report['requests'], requests)
            self.assertEqual(report['workers'].keys(), limits.keys())
            for key, result in report['workers'].items():
                expected = {}
                for n in COUNTS:
                    if n > limits[key] or (not suffix and key == 'pascal' and n == 1024):
                        expected[str(n)] = 'replay:error'
                    elif not suffix and key in ('pascal', 'dart') and n >= 584:
                        expected[str(n)] = 'replay:envelope'
                    else:
                        expected[str(n)] = 'exact'
                self.assertEqual(result, expected)

    def test_count_span_controls(self):
        from copy import deepcopy
        from count_span import chain, examples
        from counted_replay import raw
        from marker_chain import compare

        steps = chain(*examples(8423231)[0])
        xs = steps[0][2]['trace'][0]['draws']
        self.assertEqual(xs[0], 127)
        self.assertEqual(payload(steps[3][1]['blob']), body([1] + xs[1:]))
        self.assertEqual(payload(steps[4][1]['blob']), body([1, xs[1]]))
        self.assertEqual(steps[0][2]['result'], steps[1][2]['result'])
        with self.assertRaises(ValueError):
            chain(128, 0, [1, 2], 0)

        def run(mutation):
            pending = iter(deepcopy(steps))

            def send(req):
                name, original, target = next(pending)
                if mutation == 'bytes' and name == 'raise':
                    self.assertEqual(req['blob'], raw(xs))
                else:
                    self.assertEqual(req, original)
                if name == 'narrow':
                    return {} if mutation == 'accept' else {'error': 'out of range'}
                blob = target['result']['blob']
                event = target['trace'][0]
                if mutation == 'bytes' and name == 'restore':
                    blob = raw(xs)
                if mutation == 'stale' and name == 'restart':
                    blob = req['blob']
                if mutation == 'limit' and name == 'trim':
                    event['choice_nodes'][1]['constraints']['max_value'] += 1
                return dict(event=event, blob=blob)

            return compare([(127, steps)], send)['counts']

        self.assertEqual(run(None), {step: {'exact': 1} for step, _, _ in steps})
        self.assertEqual(run('bytes')['restore'], {'replay:envelope': 1})
        self.assertEqual(run('bytes')['raise'], {'exact': 1})
        self.assertEqual(run('stale')['restart'], {'replay:tape': 1})
        self.assertEqual(run('stale')['trim'], {'untested': 1})
        self.assertEqual(run('limit')['trim'], {'replay:event': 1})
        self.assertEqual(run('accept')['narrow'], {'accepted-missing': 1})

    def test_count_capacity_expansion(self):
        def read(name):
            return json.loads((REPORTS / (name + '.json')).read_text())

        old, current = [read('count-capacity-' + version) for version in ('current', 'expanded')]
        self.assertEqual(old['requests'], current['requests'])
        self.assertEqual(old['workers'].keys(), current['workers'].keys())
        for result in current['workers'].values():
            self.assertEqual(result, {str(req['program']['fail_at']): 'exact' for req in current['requests']})
        for suffix in ('', '-shrunk'):
            before = read('count-eight' + suffix + '-strict')
            after = read('count-expanded' + suffix + '-strict')
            for key in ('sources', 'workers', 'hegeltest', 'libhegel'):
                self.assertEqual(before[key], after[key])

    def test_count_span_reports(self):
        from collections import Counter
        import count_distance
        import count_span

        def read(name):
            return json.loads((REPORTS / (name + '.json')).read_text())

        first, other = read('count-span-before'), read('count-span-other')
        self.assertTrue(first['workers'].keys().isdisjoint(other['workers']))
        previous = {**first['workers'], **other['workers']}
        self.assertEqual(previous.keys(), read('count-edit')['workers'].keys())
        self.assertEqual(Counter(tuple(sorted(row['first'])) for row in previous.values()),
                         {(): 4, ('replay:envelope',): 30, ('replay:error',): 7,
                          ('replay:envelope', 'replay:error'): 1})
        seen = set()
        for seed, name in [(8423231, 'count-span'), (8423232, 'count-span-fresh'), (0, 'count-distance')]:
            rows, digest = (count_span if seed else count_distance).campaign(seed)
            report = read(name)
            self.assertEqual((report['seed'], report['sha256']), (seed, digest))
            if name == 'count-span':
                for old in (first, other):
                    self.assertEqual((old['seed'], old['sha256']), (seed, digest))
            sizes = [len(payload(steps[0][1]['blob'])) for _, steps in rows]
            self.assertEqual(max(sizes), 8192)
            if seed:
                self.assertEqual(len(rows), 10)
                seen.update(steps[0][1]['blob'] for _, steps in rows)
            else:
                self.assertEqual(sizes, [5600, 8192])
                for (n, distance), steps in rows:
                    data = payload(steps[0][1]['blob'])
                    self.assertEqual(data[12:21], data[12+distance:])
                    self.assertEqual(len(steps[0][2]['trace'][0]['draws']), n+1)
            self.assertEqual(report['workers'].keys(), previous.keys())
            for key, result in report['workers'].items():
                self.assertEqual(result['counts'], {step: {'exact': len(rows)}
                                 for step, _, _ in rows[0][1]}, key)
        self.assertEqual(len(seen), 14)

    def test_count_schedule_reports(self):
        from collections import Counter
        from count_schedule import examples
        before = json.loads((REPORTS/'count-schedule-before.json').read_text())
        paths = json.loads((REPORTS/'count-span.json').read_text())['workers'].keys()
        self.assertEqual(set(before['workers']), set('ada cobol dart fortran lira logtalk pascal prolog'.split()))
        distinct = set()
        for suffix, seed in [('', 8423241), ('-fresh', 8423242)]:
            report = json.loads((REPORTS/f'count-schedule{suffix}.json').read_text())
            cases = examples(seed)
            digest = hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()
            self.assertEqual(report['seed'], seed)
            self.assertEqual(report['sha256'], digest)
            self.assertEqual(report['inputs'], [dict(family=f, **case) for f, case, _ in cases])
            self.assertEqual(paths, report['workers'].keys())
            groups = Counter(f for f, _, _ in cases)
            self.assertEqual(set(groups), {'one', 'ten', 'extended', 'health',
                                           'one-filtered', 'ten-filtered', 'extended-filtered'})
            for name, result in report['workers'].items():
                self.assertEqual(result, {k: dict(matched=n, differences=0, errors=0)
                                          for k, n in groups.items()}, name)
            distinct.update(json.dumps(case, sort_keys=True) for _, case, _ in cases)
            if not suffix:
                self.assertEqual(before['sha256'], digest)
                self.assertEqual(before['inputs'], report['inputs'])
                for result in before['workers'].values():
                    self.assertEqual({k: row['errors'] for k, row in result.items()}, groups)
        self.assertEqual(len(distinct), 114)

    def test_count_schedule_controls(self):
        from copy import deepcopy
        from count_schedule import schedule, validate
        from conformance import compare
        rows = list(schedule(0, 8, 1, 16))
        _, case, run = rows[2]
        self.assertEqual(run['trace'][9]['draws'], [4, 3, 7, 8, 2])
        self.assertEqual(run['trace'][10]['draws'], [8, 3, 7, 8, 2, 5, 2, 8, 3])
        self.assertEqual(rows[5][2]['trace'][10]['draws'], [4, 2, 2, 2, 0])
        bad = deepcopy(run)
        # A different in-range tail still satisfies the bounds and budget.
        bad['trace'][10]['draws'][-1] = 4
        bad['trace'][10]['choice_nodes'][-1]['value'] = 4
        validate(case['program'], case['budget'], bad)
        self.assertTrue(compare(run, bad))
        bad['trace'][10]['choice_nodes'][-1]['constraints']['max_value'] = 7
        with self.assertRaisesRegex(ValueError, 'wrong counted choice'):
            validate(case['program'], case['budget'], bad)
        _, case, health = list(schedule(1, 32, 33, 11))[1]
        self.assertEqual(health['result']['check'], 'filter_too_much')
        health['trace'].pop()
        with self.assertRaisesRegex(ValueError, 'incorrect stop'):
            validate(case['program'], case['budget'], health)

    def test_empty_count_histories(self):
        from count_empty import examples
        self.check_count_history('count-empty', examples, 8423251, 16,
                                 ('random', 'empty', 'filtered', 'only-zero'), 95)

    def test_single_count_histories(self):
        from count_single import examples
        self.check_count_history('count-single', examples, 8423261, 12,
                                 ('any-fixed', 'any-shared', 'exact-fixed', 'exact-shared'), 80)

    def test_pair_count_histories(self):
        from count_pairs import examples
        self.check_count_history('count-pairs', examples, 8423271, 12,
                                 ('plain', 'even', 'lower', 'excluded'), 80, prior=18)

    def check_count_history(self, stem, examples, first_seed, size, groups, unique, prior=15):
        before = json.loads((REPORTS/f'{stem}-before.json').read_text())
        paths = json.loads((REPORTS/'count-schedule.json').read_text())['workers'].keys()
        self.assertEqual(set(before['workers']), set('ada cobol dart fortran lira logtalk pascal prolog'.split()))
        distinct = set()
        for suffix, seed in [('', first_seed), ('-fresh', first_seed+1)]:
            report = json.loads((REPORTS/f'{stem}{suffix}.json').read_text())
            cases = examples(seed)
            self.assertEqual(report['seed'], seed)
            self.assertEqual(report['sha256'], hashlib.sha256(
                json.dumps(cases, sort_keys=True).encode()).hexdigest())
            self.assertEqual(report['inputs'], [dict(family=f, **case) for f, case, _ in cases])
            distinct.update(json.dumps(case, sort_keys=True) for _, case, _ in cases)
            self.assertEqual(paths, report['workers'].keys())
            for name, result in report['workers'].items():
                self.assertEqual(result, {k: dict(matched=size, differences=0, errors=0)
                                          for k in groups}, name)
            if not suffix:
                self.assertEqual(before['sha256'], report['sha256'])
                self.assertEqual(before['inputs'], report['inputs'])
                for name, result in before['workers'].items():
                    self.assertEqual(sum(g['matched'] for g in result.values()),
                                     prior if name in ('logtalk', 'prolog') else 0)
        self.assertEqual(len(distinct), unique)

    def test_empty_count_controls(self):
        from copy import deepcopy
        from count_empty import cycle, validate
        from conformance import compare
        for maximum in (16, 17):
            rows = list(cycle(0, maximum, False, 2, 2))
            _, case, run = rows[1]
            endpoint = run['trace'][7]
            self.assertEqual(endpoint['draws'][0], maximum)
            self.assertEqual(len(endpoint['draws']), 17)
            self.assertEqual(endpoint['verdict'], 'fail' if maximum == 16 else 'interrupted')
            self.assertEqual(rows[2][2]['trace'][7]['verdict'],
                             'pass' if maximum == 16 else 'interrupted')
            bad = deepcopy(run)
            bad['trace'][6]['accepted'] = True
            with self.assertRaisesRegex(ValueError, 'continuation schedule'):
                validate(case['program'], case['budget'], bad)
            self.assertTrue(compare(run, bad))
            bad = deepcopy(run)
            bad['trace'].pop(1)
            with self.assertRaisesRegex(ValueError, 'repeat history'):
                validate(case['program'], case['budget'], bad)
            self.assertTrue(any(e.get('accepted') for e in rows[0][2]['trace']))
            self.assertEqual(rows[3][2]['result'], dict(status='pass'))

    def test_single_count_controls(self):
        from copy import deepcopy
        from conformance import compare
        from count_single import cycle, validate
        fixed, shared, *_ = cycle(2, 4, 2)
        for (_, case, run), expected in zip((fixed, shared), (6, 96)):
            self.assertEqual(run['trace'][1]['draws'], [2, 0, 0])
            self.assertEqual(run['result']['draws'], [1, 0])
            self.assertEqual(sum(e['verdict'] == 'interrupted' for e in run['trace']), expected)
            missing = deepcopy(run)
            missing['trace'].remove(next(e for e in missing['trace'] if e['verdict'] == 'interrupted'))
            with self.assertRaisesRegex(ValueError, 'interrupted attempts'):
                validate(case['program'], case['budget'], missing)
            self.assertTrue(compare(run, missing))
        _, case, run = next(cycle(0, 4, 2))
        accepted = next(e for e in run['trace'] if e.get('accepted'))
        self.assertEqual(accepted['draws'], [1, 1])
        accepted['draws'][1] = 0
        accepted['choice_nodes'][1]['value'] = 0
        with self.assertRaisesRegex(ValueError, 'lost first reading'):
            validate(case['program'], case['budget'], run)
        _, _, fixed, shared = cycle(1, 10, 24)
        self.assertEqual(fixed[2]['result']['status'], 'pass')
        self.assertEqual(shared[2]['trace'][11]['verdict'], 'fail')
        self.assertEqual(shared[2]['trace'][11]['phase'], 'generate')

    def test_pair_count_controls(self):
        from copy import deepcopy
        from count_pairs import cycle, validate
        from conformance import compare
        plain, even, lower, excluded = cycle(1, 4, False, 4, 8)
        for row, verdict in [(plain, 'pass'), (even, 'reject')]:
            probe = row[2]['trace'][8]
            self.assertEqual(probe['draws'], [1, 3])
            self.assertEqual(probe['verdict'], verdict)
            self.assertEqual(row[2]['result']['draws'], [2, 0, 0])
        self.assertEqual(even[2], lower[2])
        self.assertEqual(excluded[2]['result'], dict(status='pass'))
        self.assertEqual(sum(e['verdict'] == 'reject' for e in excluded[2]['trace']), 12)
        bad = deepcopy(even[2])
        bad['trace'][8]['verdict'] = 'pass'
        with self.assertRaisesRegex(ValueError, 'incorrect counted verdict'):
            validate(even[1]['program'], 8, bad)
        self.assertTrue(compare(even[2], bad))
        # Identical adjacent singleton retries are separate observations.
        bad = deepcopy(plain[2])
        self.assertEqual(bad['trace'][8], bad['trace'][9])
        bad['trace'].pop(9)
        with self.assertRaisesRegex(ValueError, 'missing singleton retry'):
            validate(plain[1]['program'], 8, bad)
        _, case, run = list(cycle(0, 4, False, 4, 8))[1]
        retained = next(e for e in run['trace'] if e.get('accepted'))
        self.assertEqual(retained['draws'], [2, 1, 3])
        retained['accepted'] = False
        with self.assertRaisesRegex(ValueError, 'wrong retained pair'):
            validate(case['program'], 8, run)

    def test_group_count_histories(self):
        from count_groups import examples
        self.check_count_history('count-groups', examples, 8423281, 16,
                                 ('plain', 'filtered', 'shared'), 72, prior=7)

    def test_group_exact_replay(self):
        from recheck import cases
        source = REPORTS/'count-groups-before.json'
        matrix = json.loads(source.read_text())
        selected = list(cases(matrix, ['shared']))
        self.assertEqual(len(selected), 16)
        self.assertEqual(selected[0], ('generated', dict(
            seed=275, budget=1, program=dict(kind='counted', lo=0, hi=10,
                sized=True, fail_at=1, fail_through=3, multiple_of=3))))
        evidence = json.loads((REPORTS/'count-groups-exact.json').read_text())
        self.assertIs(evidence['exact_blob'], True)
        self.assertEqual(evidence['sources'], {source.name: hashlib.sha256(source.read_bytes()).hexdigest()})
        self.assertEqual(evidence['workers'], {path: dict(replays=41, changed=41, skipped=7)
                                               for path in matrix['workers']})

    def test_group_count_controls(self):
        from copy import deepcopy
        from count_groups import cycle, validate
        from conformance import compare

        plain, filtered, shared = cycle(275, 10, 3, 3, 3, 1)
        self.assertEqual([len(row[2]['trace']) for row in (plain, filtered, shared)],
                         [110, 110, 388])
        for row, verdict, first in [(plain, 'pass', [3, 7, 3, 3]),
                                    (filtered, 'reject', [3, 7, 3, 3]),
                                    (shared, 'reject', [3, 2, 1, 1])]:
            trace = row[2]['trace']
            self.assertEqual(trace[0]['draws'], first)
            self.assertEqual(next(e for e in trace if e['draws'][0] == 2)['verdict'], verdict)
            self.assertEqual([e['draws'] for e in trace if e.get('accepted')],
                             [[3, first[1], 0, 0], [3, 0, 0, 0]])
            bad = deepcopy(row[2])
            next(e for e in bad['trace'] if e.get('accepted'))['accepted'] = False
            with self.assertRaisesRegex(ValueError, 'wrong duplicate group'):
                validate(row[1]['program'], 1, bad, 3)
            self.assertTrue(compare(row[2], bad))

        # The count and first reading coincide. Clearing that reading
        # was already tried once. Only the next change gets a callback.
        _, case, run = next(cycle(8431473, 6, 5, 6, 5, 7))
        first = [e for e in run['trace'] if e['draws'] == [5, 0, 4, 0, 3, 2]]
        self.assertEqual(len(first), 1)
        self.assertFalse(first[0]['accepted'])
        self.assertEqual(next(e['draws'] for e in run['trace'] if e.get('accepted')),
                         [5, 0, 0, 0, 3, 2])
        first[0]['accepted'] = True
        with self.assertRaisesRegex(ValueError, 'wrong individual reduction'):
            validate(case['program'], 7, run, 5)

        _, case, run = next(cycle(11370793, 8, 3, 7, 3, 14))
        first = next(e for e in run['trace'] if e.get('accepted'))
        self.assertEqual(first['draws'], [3, 5, 2, 7])
        first['accepted'] = False
        with self.assertRaisesRegex(ValueError, 'wrong retained prefix'):
            validate(case['program'], 14, run, 3)

    def test_pair_replay_evidence(self):
        from collections import Counter
        from counted_replay import variants
        def read(name):
            return json.loads((REPORTS/name).read_text())
        runs = read('counted-replay-shrunk.json')['runs']
        paths = read('count-pairs-before.json')['workers'].keys()
        controls = Counter(label for run in runs for label, *_ in variants(run))
        controls['removed-regression'] = len(read('removed-predicate-before.json')['cases'])
        for minimum in (1, 2, None):
            report = read(f'count-pairs-replay-{minimum}.json' if minimum else 'count-groups-replay.json')
            self.assertEqual(report['workers'].keys(), paths)
            self.assertEqual(report['sources'], {
                name: hashlib.sha256((REPORTS/name).read_bytes()).hexdigest()
                for name in ('counted-replay-shrunk.json', 'removed-predicate-before.json')})
            controls['history'] = sum(minimum is None or r['program']['fail_at'] == minimum for r in runs)
            self.assertGreater(controls['history'], 0)
            for path, counts in report['workers'].items():
                self.assertEqual(counts, dict(controls), path)

    def test_count_totals_controls(self):
        from copy import deepcopy
        from count_totals import chain
        from marker_chain import compare

        steps = chain(8, [2, 3, 4, 8])
        self.assertEqual(payload(steps[0][1]['blob']), body([2, 3, 4, 8]))
        self.assertEqual(payload(steps[1][1]['blob']), body([2, 3, 4]))
        self.assertEqual([t['trace'][0]['verdict'] if t else 'reject' for _, _, t in steps],
                         ['fail', 'pass', 'fail', 'pass', 'fail', 'fail', 'reject', 'fail'])
        self.assertEqual(steps[4][2]['trace'][0]['choice_nodes'][1]['constraints']['max_value'], 4)
        for xs in ([0, 4], [2, 0, 0, 1]):
            self.assertEqual(chain(4, xs)[-2][2]['trace'][0]['verdict'], 'fail')

        def trial(change):
            def send(req):
                name, wanted, target = next(row for row in queue if row[1] == req)
                if name == 'filter':
                    return {} if change == name else {'error': 'filtered'}
                event = target['trace'][0]
                blob = target['result']['blob']
                if name == change:
                    if name == 'restart':
                        blob = req['blob']
                    elif name == 'share':
                        event['choice_nodes'][1]['constraints']['max_value'] = 8
                    else:
                        event['verdict'] = 'fail' if event['verdict'] == 'pass' else 'pass'
                return dict(event=event, blob=blob)

            queue = iter(deepcopy(steps))
            return compare([(8, steps)], send)['counts']

        self.assertEqual(trial(None), {name: {'exact': 1} for name, _, _ in steps})
        for name, _, _ in steps:
            counts = trial(name)
            self.assertNotIn('exact', counts[name])
            if name != 'restart':
                self.assertEqual(counts['restart'], {'exact': 1})

    def test_count_totals_reports(self):
        from count_totals import campaign
        def read(suffix):
            return json.loads((REPORTS/f'count-totals{suffix}.json').read_text())

        before = read('-before')
        paths = json.loads((REPORTS/'count-groups.json').read_text())['workers'].keys()
        self.assertEqual(paths, before['workers'].keys())
        self.assertEqual(before['seed'], 8423291)
        examples = set()
        steps = ('restore', 'switch', 'exact', 'raise', 'share', 'multiple', 'filter', 'restart')
        for suffix, seed in [('', 8423291), ('-fresh', 8423292)]:
            report = read(suffix)
            rows, digest = campaign(seed)
            self.assertEqual((report['seed'], report['sha256']), (seed, digest))
            self.assertEqual(report['workers'].keys(), paths)
            self.assertEqual(len(rows), 16)
            for packet, chain in rows:
                examples.add(json.dumps(packet))
                self.assertEqual(tuple(step[0] for step in chain), steps)
            if not suffix:
                self.assertEqual(digest, before['sha256'])
                for name, result in before['workers'].items():
                    self.assertEqual(result['counts']['restore'], {'exact': 16}, name)
                    for step in ('switch', 'restart'):
                        self.assertEqual(result['counts'][step], {'replay:error': 16}, name)
                    for step in steps[2:-1]:
                        self.assertEqual(result['counts'][step], {'untested': 16}, name)
            for name, result in report['workers'].items():
                self.assertEqual(result['first'], {}, name)
                self.assertEqual(result['counts'], {step: {'exact': 16} for step in steps}, name)
        self.assertEqual(len(examples), 26)

    def test_total_schedule_controls(self):
        from copy import deepcopy
        from total_schedule import schedule, validate
        from recheck import changed_predicate

        scan, exact, above, shared, shared_exact, _ = schedule(42, 5, 1, 16)
        _, case, run = exact
        self.assertEqual(case['program']['fail_at'], 10)
        self.assertEqual([e['draws'] for e in run['trace'][9:11]],
                         [[5, 4, 1, 0, 3, 1], [5, 4, 1, 1, 3, 1]])
        self.assertEqual(run['trace'][:10], scan[2]['trace'][:10])
        self.assertEqual(above[2]['result']['draws'], [4, 5, 5, 2, 0])
        self.assertEqual(shared_exact[2]['result']['draws'], [5, 1, 0, 1, 1, 0])
        fixed = changed_predicate(case, run['result'])
        self.assertEqual(fixed['program']['fail_at'], 11)
        self.assertNotIn('shrink', fixed['program'])
        for index in (0, 10, 11, -1):
            bad = deepcopy(run)
            bad['trace'].pop(index)
            with self.assertRaises(ValueError):
                validate(case['program'], 16, bad)

        _, case, run = list(schedule(275, 10, 2, 14))[2]
        self.assertEqual([e['verdict'] for e in run['trace'][:3]], ['pass', 'reject', 'fail'])
        self.assertEqual(run['trace'][1]['draws'], [3, 7, 3, 3])
        self.assertEqual(sum(run['result']['draws'][1:]), 32)
        run['trace'][1]['verdict'] = 'fail'
        with self.assertRaisesRegex(ValueError, 'incorrect packet'):
            validate(case['program'], 14, run)

        _, case, run = next(schedule(0, 10, 101, 16))
        self.assertEqual(run['result'], dict(status='health_check', check='filter_too_much'))
        self.assertEqual(len(run['trace']), 54)
        run['trace'].pop()
        with self.assertRaisesRegex(ValueError, 'stopped before budget'):
            validate(case['program'], 16, run)

    def check_total_reports(self, stem, examples, first_seed, labels, size, unique, extra=()):
        from collections import Counter
        batches, failed = [], 0
        before = json.loads((REPORTS/f'{stem}-before.json').read_text())
        paths = json.loads((REPORTS/'count-totals.json').read_text())['workers'].keys()
        replay = json.loads((REPORTS/f'{stem}-replay.json').read_text())
        self.assertIs(replay['exact_blob'], True)
        self.assertEqual(replay['workers'].keys(), paths)
        self.assertEqual(before['workers'].keys(), paths)
        distinct, sources = set(), {}
        for suffix, seed in [('', first_seed), ('-fresh', first_seed+1)]:
            path = REPORTS/f'{stem}{suffix}.json'
            report = json.loads(path.read_text())
            sources[path.name] = hashlib.sha256(path.read_bytes()).hexdigest()
            cases = examples(seed)
            self.assertEqual(report['seed'], seed)
            self.assertEqual(report['workers'].keys(), paths)
            self.assertEqual(report['inputs'], [dict(family=name, **case) for name, case, _ in cases])
            self.assertEqual(report['sha256'], hashlib.sha256(
                json.dumps(cases, sort_keys=True).encode()).hexdigest())
            batches.append(cases)
            self.assertEqual(Counter(name for name, _, _ in cases), dict.fromkeys(labels, size))
            failed += sum(run['result']['status'] == 'fail' for _, _, run in cases)
            distinct.update(json.dumps(case, sort_keys=True) for _, case, _ in cases)
            if not suffix:
                for field in ('inputs', 'seed', 'sha256', 'hegeltest', 'libhegel'):
                    self.assertEqual(report[field], before[field])
            for name, groups in report['workers'].items():
                self.assertEqual(groups, {k: dict(matched=size, errors=0, differences=0)
                                          for k in labels}, name)
                for k in groups:
                    self.assertEqual(before['workers'][name][k]['errors'], size, name)
        self.assertEqual(len(distinct), unique)
        total = sum(map(len, batches))
        for path in extra:
            sources[path.name] = hashlib.sha256(path.read_bytes()).hexdigest()
            # Supplemental batches here consist entirely of recorded failures.
            count = len(json.loads(path.read_text())['inputs'])
            total += count
            failed += count
        self.assertEqual(replay['sources'], sources)
        for name, result in replay['workers'].items():
            self.assertEqual(result, dict(replays=failed, changed=failed, skipped=total-failed), name)
        return batches

    def test_total_schedule_reports(self):
        from collections import Counter
        from total_schedule import examples
        for cases in self.check_total_reports('total-schedule', examples, 8423301,
                                              ('scan', 'exact', 'above'), 24, 113):
            self.assertEqual(Counter(r['result']['status'] for _, _, r in cases),
                             {'fail': 28, 'health_check': 4, 'pass': 40})

    def test_first_property_in_readme(self):
        import subprocess
        import sys
        from total_schedule import schedule

        root = REPORTS.parents[1]
        lesson = (root / 'README.md').read_text().split('## Try a failing property')[1].split('## How it works')[0]
        example = lesson.split("python3 -S - <<'PY'\n")[1].split('\nPY\n')[0]
        _, exact, above, *_ = schedule(42, 5, 1, 16)
        for predicate, case, packet in [('<= 10', above, 8), ('!= 10', exact, 11)]:
            with self.subTest(predicate=predicate):
                run = case[2]
                self.assertEqual(next(i for i, e in enumerate(run['trace'], 1)
                                      if e['verdict'] == 'fail'), packet)
                expected = f"Alarm {run['result']['draws'][1:]}"
                self.assertIn(expected, lesson)
                output = subprocess.check_output(
                    [sys.executable, '-S', '-'], cwd=root / 'implementations/python',
                    input=example.replace('<= 10', predicate), text=True, timeout=15)
                self.assertEqual(output.strip(), expected)

    def test_total_empty_controls(self):
        from copy import deepcopy
        from count_empty import validate
        from total_empty import cycle

        empty, exact, filtered, random = cycle(0, 5, False, 3, 2)
        for _, case, run in (empty, exact, filtered, random):
            self.assertEqual(run['result']['draws'], [0])
            self.assertEqual(sum(e['phase'] == 'unreported' for e in run['trace']), 5)
        self.assertTrue(any(e['verdict'] == 'reject' for e in filtered[2]['trace']))
        _, case, run = exact
        for field, value in [('accepted', True), ('verdict', 'pass'), ('draws', []),
                             ('choice_nodes', [])]:
            damaged = deepcopy(run)
            event = next(e for e in damaged['trace'] if e['verdict'] == 'interrupted')
            event[field] = value
            with self.assertRaises(ValueError):
                validate(case['program'], 2, damaged)
        bad = deepcopy(run)
        bad['trace'].pop(2)
        with self.assertRaises(ValueError):
            validate(case['program'], 2, bad)

    def test_total_empty_reports(self):
        from collections import Counter
        from total_empty import examples
        batches = self.check_total_reports('total-empty', examples, 8423311,
                                           ('empty', 'exact', 'filtered', 'random'), 16, 94)
        probes = [Counter(e['verdict'] for _, _, r in cases for e in r['trace']
                          if e['phase'] == 'shrink') for cases in batches]
        self.assertEqual(probes, [
            {'interrupted': 1125, 'fail': 64, 'reject': 15, 'pass': 25},
            {'interrupted': 1233, 'fail': 62, 'reject': 14, 'pass': 22},
        ])

    def test_total_empty_witnesses(self):
        from copy import deepcopy
        from total_empty import oracle
        from conformance import compare

        report = json.loads((REPORTS/'total-empty-witnesses.json').read_text())
        self.assertEqual([w['case']['budget'] for w in report['examples']], [1, 2])
        for witness in report['examples']:
            case = witness['case']
            p, seed, budget = case['program'], case['seed'], case['budget']
            for hi in range(3):
                run = oracle.record(dict(p, hi=hi), seed, budget)
                self.assertFalse(any(e['verdict'] == 'interrupted' for e in run['trace']))
            run = oracle.record(p, seed, budget)
            expected = dict(trace=run['trace'], result=run['result'])
            observed = deepcopy(expected)
            event = observed['trace'][witness['trace_index']]
            self.assertEqual(event['verdict'], 'interrupted')
            self.assertEqual(event['draws'], witness['expected_draws'])
            event['draws'] = witness['observed_draws']
            self.assertEqual(compare(expected, observed)['category'], witness['category'])

    def test_recheck_restores_unsigned_seed(self):
        from recheck import restore_seed
        from reference import encode

        for n in (0, 2**63-1, 2**63, 2**64-1):
            case = dict(seed=n, budget=2, program=dict(kind='counted-sum'))
            wire = encode(case)
            self.assertEqual(restore_seed(wire), case)
            self.assertEqual(encode(restore_seed(wire)), wire)
        with self.assertRaises(ValueError):
            restore_seed(dict(seed=['integer', '18446744073709551615.0']))

    def test_total_unit_controls(self):
        from copy import deepcopy
        from total_unit import cycle, validate

        positive, bounded = cycle(42, 2, 16, False)
        _, case, run = positive
        self.assertEqual(case['seed'], 42)
        probes = [e for e in run['trace'] if e['phase'] == 'shrink']
        self.assertEqual([e['draws'] for e in probes],
                         [[0], [1, 1], [1, 0], [2, 1, 0], [1, 2]])
        self.assertEqual([e['verdict'] for e in probes], ['pass','fail','pass','fail','fail'])
        self.assertEqual(bounded[2]['trace'][-2]['verdict'], 'pass')
        self.assertEqual(bounded[2]['result'], run['result'])
        for index in (1, 3):
            bad = deepcopy(run)
            event = [e for e in bad['trace'] if e['phase'] == 'shrink'][index]
            event['accepted'] = not event['accepted']
            with self.assertRaisesRegex(ValueError, 'accepted reduction'):
                validate(case['program'], 16, bad)
        wrong = deepcopy(bounded[2])
        wrong['trace'][-2]['verdict'] = 'fail'
        with self.assertRaisesRegex(ValueError, 'incorrect counted verdict'):
            validate(bounded[1]['program'], 16, wrong)

    def test_total_unit_reports(self):
        from total_unit import examples
        batches = self.check_total_reports('total-unit', examples, 8423321,
                                           ('positive', 'bounded'), 16, 50)
        for cases, interrupted, accepted, changes in zip(batches, (2160, 1776), (24, 22), (39, 27)):
            probes = [e for _, _, r in cases for e in r['trace'] if e['phase'] == 'shrink']
            self.assertEqual(sum(e['verdict'] == 'interrupted' for e in probes), interrupted)
            self.assertEqual(sum(e['accepted'] for e in probes), accepted)
            self.assertEqual(sum(a['verdict'] != b['verdict']
                                 for (_, _, x), (_, _, y) in zip(cases[::2], cases[1::2])
                                 for a, b in zip(x['trace'], y['trace'])), changes)

    def test_total_unit_holdout(self):
        from total_unit import examples

        first, fresh, extra = [json.loads((REPORTS/f'total-unit{s}.json').read_text())
                               for s in ('', '-fresh', '-holdout')]
        self.assertEqual(extra['seed'], 6614336215161530687)
        self.assertEqual(extra['revision'], first['revision'])
        cases = examples(extra['seed'])
        self.assertEqual(extra['sha256'], hashlib.sha256(
            json.dumps(cases, sort_keys=True).encode()).hexdigest())
        self.assertEqual(extra['inputs'], [dict(family=k, **c) for k, c, _ in cases])
        self.assertEqual(extra['workers'], first['workers'])
        def requests(report):
            return {json.dumps(c, sort_keys=True) for c in report['inputs']}
        self.assertEqual(len(requests(extra) - requests(first) - requests(fresh)), 20)

    def test_total_lower_controls(self):
        from copy import deepcopy
        from total_unit import cycle, validate

        positive, bounded = cycle(275, 10, 1, False, lower=True)
        _, case, run = positive
        self.assertEqual(case['seed'], 275)
        self.assertEqual(run['trace'][0]['draws'], [3, 7, 3, 3])
        probes = [e for e in run['trace'] if e['phase'] == 'shrink']
        self.assertEqual(len(probes), 64)
        self.assertEqual([e['draws'] for e in probes[:6]],
                         [[0], [1, 7], [1, 0], [7], [7], [1, 1]])
        self.assertEqual([e['draws'] for e in probes if e['accepted']], [[1, 7], [1, 1]])
        self.assertEqual(run['result'], bounded[2]['result'])
        for index in (9, 10):
            bad = deepcopy(run)
            bad['trace'].pop(index)
            with self.assertRaisesRegex(ValueError, 'prefix reduction'):
                validate(case['program'], 1, bad, lower=True)
        same, _ = cycle(12, 2, 1, False, lower=True)
        self.assertEqual(same[2]['trace'][0]['draws'][:2], [2, 2])
        self.assertFalse(any(e['verdict'] == 'interrupted' for e in same[2]['trace']))
        bad = deepcopy(run)
        bad['trace'].pop(-2)
        with self.assertRaisesRegex(ValueError, 'repair schedule'):
            validate(case['program'], 1, bad, lower=True)

    def test_total_lower_reports(self):
        from collections import Counter
        from total_lower import examples
        batches = self.check_total_reports('total-lower', examples, 8423331,
                                           ('positive', 'bounded'), 16, 50,
                                           extra=(REPORTS/'total-values.json',))
        for cases, partial, changes in zip(batches, ({1: 48, 2: 4992}, {1: 56, 2: 4296}), (45, 31)):
            self.assertEqual(Counter(len(e['draws']) for _, _, run in cases for e in run['trace']
                                     if e['verdict'] == 'interrupted'), partial)
            self.assertEqual(sum(a['verdict'] != b['verdict']
                                 for (_, _, x), (_, _, y) in zip(cases[::2], cases[1::2])
                                 for a, b in zip(x['trace'], y['trace'])), changes)

    def test_total_values_report(self):
        from total_values import examples

        report = json.loads((REPORTS/'total-values.json').read_text())
        first = json.loads((REPORTS/'total-lower.json').read_text())
        self.assertEqual(report['seed'], 8423333)
        cases = examples(report['seed'])
        self.assertEqual(report['inputs'], [dict(family=k, **c) for k, c, _ in cases])
        self.assertEqual(report['sha256'], hashlib.sha256(
            json.dumps(cases, sort_keys=True).encode()).hexdigest())
        self.assertEqual(report['workers'].keys(), first['workers'].keys())
        self.assertEqual(len(cases), 36)
        for relation in ('same', 'different'):
            for window in ('positive', 'bounded'):
                label = f'{relation}-{window}'
                runs = [run for k, _, run in cases if k == label]
                self.assertEqual(sorted(r['trace'][0]['draws'][1] for r in runs), list(range(2, 11)))
                for run in runs:
                    n, x = run['trace'][0]['draws'][:2]
                    self.assertEqual(n == x, relation == 'same')
                    self.assertEqual(run['result']['status'], 'fail')
                    self.assertEqual(sum(e['draws'] == [x] for e in run['trace']),
                                     0 if n == x else 2)
                for name, groups in report['workers'].items():
                    self.assertEqual(groups[label], dict(matched=9, errors=0, differences=0), name)
