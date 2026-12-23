from copy import deepcopy
import hashlib
import json
import unittest

from test_wide_replay import DIRECTORY, report
import cardinality_history as seam
import unsigned_history as unsigned
import wide_interval_history as wide


class WordHistories(unittest.TestCase):
    def test_unsigned(self):
        self.check_campaign(unsigned, 'unsigned-history', 10, (1480001, 1480157), 132,
                            'cross cross_replay upper upper_replay search replay repair')

    def test_signed_tails(self):
        self.check_campaign(wide, 'wide-interval-history', 12, (1480301, 1480477), 138,
                            'positive positive_replay positive_repair negative negative_replay negative_repair')

    def test_cardinality(self):
        self.check_campaign(seam, 'cardinality-history', 12, (1481001, 1481137), 138,
                            'positive positive_replay positive_repair negative negative_replay negative_repair')
        control = report('cardinality-history-control')
        self.assertEqual(control['sha256'], report('cardinality-history')['sha256'])
        for step, group in control['workers']['c-low-byte'].items():
            expected = {'exact': 12} if '_' in step else {'exact': 3, 'generate:.choice_nodes': 9}
            self.assertEqual(group['counts'], expected)
        for sign in (False, True):
            xs = [2**127-1, 2**127, 2**127]
            if sign:
                xs = [-v-1 for v in xs]
            self.assertTrue(seam.crosses(xs, sign))
            self.assertFalse(seam.crosses([*xs[:2], xs[0]], sign))
            self.assertFalse(seam.crosses([xs[1]]*3, sign))
        a, b = report('c-cardinality-1481201')['batches']
        self.assertEqual((a['family'], b['family']), ('integer-i128-seam', 'signed-cardinality'))
        for batch in (a, b):
            self.assertEqual((len(batch['inputs']), batch['failures']), (80, 0))
            self.assertGreater(len({r['budget'] for r in batch['inputs']}), 1)

    def check_campaign(self, module, name, count, seeds, distinct, names):
        inputs = set()
        for fresh, seed in enumerate(seeds):
            examples, histories, digest = module.campaign(seed)
            self.assertEqual(len(examples), count)
            if module is wide:
                self.assertTrue(any(r['span'] > 2**64 for r in examples))
                self.assertTrue(any(r['bits'] == 127 for r in examples))
            for history in histories:
                inputs.update(json.dumps(req, sort_keys=True) for _, req, _ in history)
            for suffix in (['-fresh'] if fresh else ['-before', '']):
                data = report(name+suffix)
                self.assertEqual((data['seed'], data['examples'], data['sha256']), (seed, examples, digest))
                expected = {'c', 'lua', 'java', 'python', 'python-frontend'}
                if module is seam:
                    expected.add('racket')
                    self.assertTrue(any(r['count'] == 2 for r in examples))
                    self.assertTrue(any(r['count'] > 2**64 for r in examples))
                self.assertEqual(set(data['workers']), expected)
                for worker, groups in data['workers'].items():
                    self.assertEqual(set(groups), set(names.split()))
                    blocked = worker == 'lua' or (worker == 'c' and suffix == '-before')
                    for step, group in groups.items():
                        category = 'replay:error' if step.endswith(('replay', 'repair')) else 'worker'
                        self.assertEqual(group['counts'], {category if blocked else 'exact': count})
                        self.assertEqual('first' in group, blocked)
        self.assertEqual(len(inputs), distinct)

    def test_faults(self):
        p = dict(kind='integer', lo=2**63-1, hi=2**63+23, fail_at=2**63,
                 fail_through=2**63+23, multiple_of=2, scale=1, offset=0)
        run = unsigned.ref.record(p, 0, budget=11)
        self.assertEqual(unsigned.validate_search(p, run), 2**63)
        for fault in ('tag', 'adoption', 'residue'):
            mutant = deepcopy(run)
            trace = mutant['trace']
            if fault == 'tag':
                trace[-1]['choice_nodes'][0]['value'] = 2**63
            elif fault == 'adoption':
                next(e for e in trace if e.get('accepted'))['accepted'] = False
            else:
                next(e for e in trace if e['verdict'] == 'reject')['verdict'] = 'pass'
            with self.assertRaises(ValueError):
                unsigned.validate_search(p, mutant)
        control = report('wide-interval-history-control')
        self.assertEqual(control['sha256'], report('wide-interval-history')['sha256'])
        for name, group in control['workers']['c-short-width'].items():
            expected = {'exact': 12} if '_' in name else {'exact': 9, 'generate:.choice_nodes': 3}
            self.assertEqual(group['counts'], expected)

    def test_rechecks(self):
        for name, count in [('c-dependent-wide', 477), ('c-wide-rounding', 193),
                            ('c-cardinality-recheck', 454)]:
            data = report(name)
            self.assertEqual(sum(s['count'] for s in data['sources'].values()), count)
            for file, source in data['sources'].items():
                self.assertEqual(hashlib.sha256((DIRECTORY/file).read_bytes()).hexdigest(), source['sha256'])
                self.assertEqual(data['workers']['c'][file], dict(matched=source['count'], differences=0, errors=0))
        previous = report('c-wide-rounding-before')
        self.assertEqual(previous['sources'], report('c-wide-rounding')['sources'])
        self.assertEqual(sum(r['differences'] for r in previous['workers']['c'].values()), 3)
        for name, failures in [('c-unsigned-1480213', [0]*5), ('c-wide-1480559', [0]*4+[36])]:
            batches = report(name)['batches']
            self.assertEqual([b['failures'] for b in batches], failures)
            for batch in batches:
                self.assertEqual(len(batch['inputs']), batch['cases'])
                self.assertGreater(len({r['budget'] for r in batch['inputs']}), 1)
        witness, = batches[-1]['findings']
        self.assertEqual(witness['reduced']['program'], dict(kind='integer', lo=2**127-1, hi=2**127))
        self.assertEqual(witness['difference'], dict(category='worker', error='unsupported'))

    def test_racket_histories(self):
        for law, scores in [('dependent-history', (20, 10, 40)),
                            ('unsigned-history', (50, 0, 20)),
                            ('wide-interval-history', (24, 0, 48))]:
            for suffix in ('-before', '', '-fresh'):
                batch = report('racket-'+law+suffix)
                source = report(law+suffix)
                for key in ('seed', 'sha256', 'examples', 'hegeltest', 'libhegel'):
                    self.assertEqual(batch[key], source[key])
                groups = batch['workers']['racket']
                if suffix == '-before':
                    self.assertEqual(tuple(sum(g['counts'].get(k, 0) for g in groups.values())
                                           for k in ('exact', 'generate:.verdict', 'replay:error')), scores)
                else:
                    self.assertEqual(groups, source['workers']['java'])
        history = report('racket-dependent-wide')
        c = report('c-dependent-wide')
        self.assertEqual(history['sources'], c['sources'])
        self.assertEqual(history['workers']['racket'], c['workers']['c'])

    def test_racket_floor(self):
        from differential import FAMILIES
        floor = report('racket-floor-1480729')
        self.assertFalse(floor['control'])
        self.assertEqual([b['family'] for b in floor['batches']], list(FAMILIES[:33]))
        for batch in floor['batches']:
            self.assertEqual((len(batch['inputs']), batch['failures']), (10, 0))
            self.assertGreater(len({r['budget'] for r in batch['inputs']}), 1)
        control = report('racket-control-1480799')
        self.assertTrue(control['control'])
        batch, = control['batches']
        self.assertEqual((batch['cases'], batch['failures']), (8, 4))
        self.assertEqual(batch['findings'][0]['difference']['field'], '.choice_nodes[0].was_forced')

    def test_distant_origins(self):
        import distant_history
        inputs = set()
        for seed, suffixes in [(1481301, ['-before', '']), (1481437, ['-fresh'])]:
            rows, cases, digest = distant_history.campaign(seed)
            self.assertEqual(len(rows), 16)
            inputs.update(json.dumps(req, sort_keys=True) for h in cases for _, req, _ in h)
            names = {f'{sign}_{bits}{suffix}' for bits in (128, 190) for sign in ('lower', 'upper')
                     for suffix in ('', '_replay', '_repair')}
            for suffix in suffixes:
                data = report('distant-history'+suffix)
                self.assertEqual((data['seed'], data['examples'], data['sha256']), (seed, rows, digest))
                self.assertEqual(set(data['workers']), {'c', 'lua', 'python', 'python-frontend', 'java', 'racket'})
                for worker, groups in data['workers'].items():
                    self.assertEqual(set(groups), names)
                    for step, group in groups.items():
                        replay = step.endswith(('replay', 'repair'))
                        blocked = worker == 'lua' or (worker == 'c' and suffix == '-before' and not replay)
                        error = 'replay:error' if replay else 'worker'
                        self.assertEqual(group['counts'], {error if blocked else 'exact': 16})
        self.assertEqual(len(inputs), 372)
        control = report('distant-history-control')
        self.assertEqual(control['sha256'], report('distant-history')['sha256'])
        groups = control['workers']['c-narrow-origin']
        self.assertEqual(set(groups), names)
        for step, group in groups.items():
            fault = 'shrink:.verdict' if step.startswith('lower') else 'shrink:.choice_nodes'
            self.assertEqual(group['counts'], {'exact' if step.endswith(('replay', 'repair')) else fault: 16})

    def test_distant_rechecks(self):
        from recheck import cases
        data = report('c-distance-recheck')
        seen = set()
        self.assertEqual(sum(s['count'] for s in data['sources'].values()), 368)
        for file, source in data['sources'].items():
            raw = (DIRECTORY/file).read_bytes()
            self.assertEqual(hashlib.sha256(raw).hexdigest(), source['sha256'])
            errors = 0
            for _, req in cases(json.loads(raw), None):
                p = req['program']
                errors += p['lo'] < -2**191 or p['hi'] >= 2**191
                seen.add(json.dumps(req, sort_keys=True))
            group = data['workers']['c'][file]
            self.assertEqual((group['matched'], group['errors'], group['differences']),
                             (source['count']-errors, errors, 0))
            self.assertEqual(group['error']['message'], 'unsupported')
        self.assertEqual(len(seen), 366)
        batches = report('c-distance-1481599')['batches']
        self.assertEqual([b['failures'] for b in batches], [0, 19, 7])
        for b in batches[1:]:
            witness, = b['findings']
            self.assertEqual(witness['reduced']['program']['lo'], 2**191+1)
            self.assertEqual(witness['difference'], dict(category='worker', error='unsupported'))
