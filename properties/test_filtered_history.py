from copy import deepcopy
import unittest

from conformance import compare
from filtered_history import campaign, inputs, validate
from test_wide_replay import report


class FilteredHistory(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rows, cls.cases, cls.digest = campaign(1473801)

    def test_witness_and_mutations(self):
        runs = {name: run for name, _, run in self.cases[0]}
        base = runs['base']
        self.assertEqual(base['result']['draws'], [32])
        self.assertEqual(len(runs['positive_short']['trace']), 7)
        self.assertEqual(runs['negative']['result']['draws'], [-26])
        row = self.rows[0]
        for phase in ('generate', 'shrink'):
            broken = deepcopy(base)
            event = next(e for e in broken['trace'] if e['phase'] == phase and e['verdict'] == 'reject')
            event['verdict'] = 'pass'
            with self.assertRaisesRegex(ValueError, 'predicate order'):
                validate(row['program'], row['budget'], broken['trace'])
            self.assertTrue(compare(base, broken))
        broken = deepcopy(base)
        next(e for e in broken['trace'] if e.get('accepted'))['accepted'] = False
        self.assertEqual(compare(base, broken)['field'], '.accepted')
        broken = deepcopy(base)
        broken['trace'][-1]['draws'] = [34]
        broken['trace'][-1]['choice_nodes'][0]['value'] = 34
        with self.assertRaisesRegex(ValueError, 'closest'):
            validate(row['program'], row['budget'], broken['trace'])

    def test_evidence(self):
        cohort = report('projection-frames')['workers'].keys()
        for suffix, batch in [('-before', (self.rows, self.cases, self.digest)),
                              ('', (self.rows, self.cases, self.digest)),
                              ('-fresh', campaign(1473923))]:
            rows, cases, digest = batch
            data = report('filtered-history' + suffix)
            self.assertEqual(data['examples'], rows)
            self.assertEqual(data['sha256'], digest)
            self.assertEqual(data['inputs'], inputs(cases))
            self.assertEqual(data['workers'].keys(), cohort)
            self.assertEqual({r['program']['offset'] for r in rows}, {0, 1})
            self.assertEqual({r['program']['fail_at'] > 0 for r in rows}, {False, True})
            names = {name for name, *_ in cases[0]}
            self.assertEqual(len(names), 9)
            for key, results in data['workers'].items():
                self.assertEqual(results.keys(), names)
                for name, result in results.items():
                    replay = name.endswith(('_replay', '_repair'))
                    short = name.endswith('_short')
                    blocked = key in ('ada', 'cobol', 'dart', 'fortran', 'lira', 'pascal')
                    blocked |= key == 'c' and suffix == '-before'
                    blocked |= key in ('kotlin', 'lua', 'prolog', 'logtalk') and not short
                    missed = blocked and not replay
                    self.assertEqual(result['counts'], {'worker' if missed else 'exact': 12},
                                     (suffix, key, name))
                    self.assertEqual('first' in result, missed)


class PrecisionHistory(unittest.TestCase):
    def test_precision(self):
        import json
        from filtered_precision_history import campaign
        from filtered_precision_public import run

        workers = {'cobol', 'c', 'lua', 'java', 'kotlin', 'racket', 'python', 'python-frontend'}
        names = {sign + step for sign in ('positive', 'negative')
                 for step in ('_short', '', '_replay', '_reject', '_repair')}
        distinct = set()
        for seed, suffix in [(1494001, ''), (1494127, '-fresh')]:
            rows, histories, digest = campaign(seed)
            self.assertEqual({row['shift'] > 0 for row in rows}, {False, True})
            for history in histories:
                self.assertEqual({name for name, *_ in history}, names)
                distinct.update(json.dumps(req, sort_keys=True) for _, req, _ in history)
                for name, req, run_data in history:
                    if name.endswith('_reject'):
                        event, = run_data['trace']
                        self.assertEqual(event['verdict'], 'reject')
                        self.assertTrue(req['observe_rejection'])
                        self.assertNotEqual(event['draws'][0], float(event['draws'][0]))
                        rounded = deepcopy(run_data)
                        rounded['trace'][0]['draws'][0] = int(float(event['draws'][0]))
                        self.assertTrue(compare(run_data, rounded))
            for tag in ([suffix] if suffix else ['-before', '', '-control']):
                data = report('filtered-precision-history'+tag)
                self.assertEqual((data['seed'], data['examples'], data['sha256']), (seed, rows, digest))
                self.assertEqual(set(data['workers']), {'raw-parity'} if tag == '-control' else workers)
                for key, groups in data['workers'].items():
                    self.assertEqual(set(groups), names)
                    for step, group in groups.items():
                        counts = {'exact': 12}
                        if tag == '-before' and key == 'cobol':
                            if step.endswith('_reject'):
                                counts = {'replay:error': 12}
                            elif not step.endswith(('_repair', '_replay')):
                                counts = {'worker': 12}
                        if tag == '-control' and not step.endswith(('_repair', '_replay', '_reject')):
                            counts = {'generate:.verdict': 6, 'exact': 6}
                        self.assertEqual(group['counts'], counts)
            public = run(seed)
            self.assertEqual(public, report('filtered-precision-public'+suffix))
            self.assertEqual(public['subsets'], {s: dict(exact=12, total=12) for s in names})
        self.assertEqual(len(distinct), 240)

    def test_cobol_histories(self):
        for name, count in [('anchored', 16), ('affine', 17), ('filtered', 12), ('signed-tie', 12)]:
            for suffix in ['-before', '', '-fresh']:
                main = report(name+'-history'+('' if suffix == '-before' else suffix))
                saved = report('cobol-'+name+'-history'+suffix)
                for key in ('seed', 'sha256', 'examples', 'hegeltest', 'libhegel'):
                    self.assertEqual(main[key], saved[key])
                groups = saved['workers']['cobol']
                self.assertEqual(set(groups), set(main['workers']['java']))
                for step, group in groups.items():
                    replay = step.endswith(('repair', 'replay', 'opposite'))
                    if replay:
                        outcome = 'replay:error' if '_60' in step else 'exact'
                    else:
                        outcome = 'worker' if suffix == '-before' or step.endswith(('_53', '_60')) else 'exact'
                    self.assertEqual(group['counts'], {outcome: count}, (name, suffix, step))
        for seed, total in [(1494187, 5), (1494397, 6)]:
            batch = report(f'cobol-scalar-{seed}')
            self.assertEqual(batch['seed'], seed)
            self.assertEqual(len({b['family'] for b in batch['batches']}), total)
            for b in batch['batches']:
                self.assertEqual((len(b['inputs']), b['failures'], b['findings']), (24, 0, []))
                self.assertGreater(len({x['budget'] for x in b['inputs']}), 1)

    def test_historical_requests(self):
        saved = report('cobol-scalar-recheck')
        self.assertEqual(saved['sources'], report('kotlin-scalar-recheck')['sources'])
        for key, prior in [('previous', True), ('cobol', False)]:
            groups = saved['workers'][key]
            self.assertEqual(groups.keys(), saved['sources'].keys())
            for name, result in groups.items():
                total = saved['sources'][name]['count']
                matches = (64 if prior else 478) if name == 'java-scalar.json' else (0 if prior else total)
                self.assertEqual((result['matched'], result['errors'], result['differences']),
                                 (matches, total - matches, 0))


class DiffuseHistory(unittest.TestCase):
    def test_diffuse_reports(self):
        import json
        from diffuse_history import campaign
        from diffuse_tuple import campaign as tuples
        from filtered_precision_public import run

        workers = {'cobol', 'c', 'lua', 'java', 'kotlin', 'racket', 'python', 'python-frontend'}
        scalar = {'absent'} | {side + suffix for side in ('positive', 'negative')
                               for suffix in ('_short', '', '_replay', '_reject', '_repair')}
        for slug, generate, seeds, names, controls, total in [
                ('diffuse-history', campaign, (1495001, 1495123), scalar, {'omit'}, 220),
                ('diffuse-tuple', tuples, (1495501, 1495537), {'following', 'nested'},
                 {'skip', 'truncated'}, 38)]:
            distinct = set()
            for seed, suffix in zip(seeds, ('', '-fresh'), strict=True):
                rows, histories, digest = generate(seed)
                self.assertEqual(len(histories), 10)
                for history in histories:
                    self.assertEqual({step for step, *_ in history}, names)
                    distinct.update(json.dumps(req, sort_keys=True) for _, req, _ in history)
                for tag in ([suffix] if suffix else ['-before', '', '-control']):
                    data = report(slug+tag)
                    self.assertEqual((data['seed'], data['examples'], data['sha256']), (seed, rows, digest))
                    self.assertEqual(set(data['workers']), controls if tag == '-control' else workers)
                    for worker, groups in data['workers'].items():
                        self.assertEqual(set(groups), names)
                        for step, group in groups.items():
                            outcome = 'exact'
                            if worker == 'c' and generate is tuples:
                                outcome = 'worker'
                            if worker == 'cobol' and tag == '-before' and not step.endswith(
                                    ('_replay', '_reject', '_repair')):
                                outcome = 'worker'
                            if tag == '-control' and (generate is tuples or step in ('positive', 'negative')):
                                outcome = 'generate:.choice_nodes'
                                diff = group['first']['difference']
                                index = 1 if worker == 'skip' else 0
                                self.assertEqual(diff['field'], f'.choice_nodes[{index}].value')
                                expected = {'skip': (71, 47), 'truncated': (65535, -1), 'omit': (65535, 63262)}
                                self.assertEqual((diff['rust'], diff['candidate']), expected[worker])
                            self.assertEqual(group['counts'], {outcome: 10}, (slug, tag, worker, step))
                if generate is campaign:
                    public = run(seed, diffuse=True)
                    self.assertEqual(public, report('diffuse-public'+suffix))
                    self.assertEqual(public['subsets'], {s: dict(exact=10, total=10) for s in names})
            self.assertEqual(len(distinct), total)

    def test_cobol_recheck(self):
        saved = report('cobol-diffuse-recheck')
        self.assertEqual(saved['sources'], report('cobol-scalar-recheck')['sources'])
        self.assertEqual(saved['workers']['cobol'], {
            name: dict(matched=meta['count'], errors=0, differences=0)
            for name, meta in saved['sources'].items()})
        for seed, count in [(1495187, 3), (1495397, 4)]:
            data = report(f'cobol-diffuse-{seed}')
            self.assertEqual(data['seed'], seed)
            self.assertEqual(len({b['family'] for b in data['batches']}), count)
            for b in data['batches']:
                self.assertEqual((len(b['inputs']), b['failures'], b['findings']), (24, 0, []))
                self.assertGreater(len({x['budget'] for x in b['inputs']}), 1)
