import hashlib
import json
import unittest

from cdf_boundary import boundary
from cdf_window import histories
from filtered_precision_public import run
from recheck import cases as archived_cases, restore_seed
from test_projection_edges import WORKERS
from test_wide_replay import DIRECTORY, report


class Cutoff(unittest.TestCase):
    def check_report(self, slug, sample, seed, workers, faults=None):
        rows, cases, digest = sample
        data = report(slug)
        self.assertEqual((data['seed'], data['examples'], data['sha256']), (seed, rows, digest))
        self.assertEqual(set(data['workers']), workers)
        for worker, groups in data['workers'].items():
            self.assertEqual(set(groups), {name for name, *_ in cases[0]})
            for name, group in groups.items():
                if name in (faults or {}).get(worker, ()):
                    self.assertEqual(group['counts'], {'generate:.choice_nodes': len(rows)})
                    first = group['first']
                    self.assertEqual(first['index'], 0)
                    diff = first['difference']
                    expected = next(r for step, _, r in cases[0] if step == name)
                    self.assertEqual(diff['rust_draws'], expected['trace'][diff['call']]['draws'])
                    self.assertNotEqual(diff['candidate_draws'], diff['rust_draws'])
                else:
                    self.assertEqual(group, dict(counts=dict(exact=len(rows))))

    def test_cutoff(self):
        requests = set()
        for seed, tag in [(1502107, ''), (1502281, '-fresh')]:
            sample = histories(seed)
            self.check_report('cdf-window'+tag, sample, seed, WORKERS)
            for key in ('cpp', 'cpp-adapted'):
                self.check_report(key+'-cdf-window'+tag, sample, seed, {key})
            rows, cases, _ = sample
            self.assertEqual({(abs(r['lo']).bit_length()-1, r['lo'] < 0) for r in rows},
                             {(i, sign) for i in range(44, 51) for sign in [False, True]})
            requests.update(json.dumps(q, sort_keys=True) for h in cases for _, q, _ in h)
            public = run(seed, cutoff=True)
            self.assertEqual(public, report('cdf-window-public'+tag))
            self.assertEqual(public['subsets'], {n: dict(exact=14, total=14) for n, *_ in cases[0]})
            if not tag:
                inverse = {'raw', 'short', 'mapped'}
                self.check_report('cdf-window-before', sample, seed, WORKERS, {'cobol': inverse})
                mutations = dict(inverse={'uniform'}, uniform=inverse, truncated=inverse)
                self.check_report('cdf-window-control', sample, seed, set(mutations), mutations)
        self.assertEqual(len(requests), 224)
        sample = boundary(0)
        self.check_report('cdf-boundary', sample, 0, WORKERS | {'before'},
                          {'before': {'last_uniform', 'first_inverse'}})
        for key in ('cpp', 'cpp-adapted'):
            self.check_report(key+'-cdf-boundary', sample, 0, {key})
        requests.update(json.dumps(q, sort_keys=True) for _, q, _ in sample[1][0])
        self.assertEqual(len(requests), 230)

    def test_history(self):
        for law, tags, size in [('shifted-tail', ['', '-fresh'], 12),
                                ('tail-sweep', ['-1501777', '-1501973'], 126)]:
            self.assertEqual(report(law+'-current'), dict(cobol={}, kotlin={}))
            for tag in tags:
                old = report(law+tag)
                new = report('cobol-'+law+tag)
                for key in ['sha256', 'examples', 'seed', 'hegeltest', 'libhegel']:
                    self.assertEqual(new[key], old[key])
                self.assertEqual(new['workers'], {'cobol': old['workers']['c']})
                for group in new['workers']['cobol'].values():
                    self.assertEqual(group['counts'], dict(exact=size))
        archive = report('cobol-cdf-history')
        prior = report('kotlin-tail-history')
        self.assertEqual(archive['sources'], prior['sources'])
        programs = [json.dumps(restore_seed(q), sort_keys=True)
                    for filename in archive['sources']
                    for _, q in archived_cases(report(filename.removesuffix('.json')), None)]
        self.assertEqual((len(programs), len(set(programs))), (1143, 1128))
        self.assertEqual(archive['workers'], {'cobol': prior['workers']['kotlin']})

    def test_fresh(self):
        fresh = report('cdf-fresh')
        self.assertEqual(fresh['seed'], 1502417)
        self.assertEqual([b['family'] for b in fresh['batches']], ['shifted-window', 'shifted-divisible'])
        for batch in fresh['batches']:
            self.assertEqual((batch['failures'], len(batch['inputs'])), (0, 48))
            self.assertGreater(len({q['budget'] for q in batch['inputs']}), 1)
        replay = report('cdf-replay')
        self.assertTrue(replay['exact_blob'])
        self.assertEqual(replay['workers'], {'cobol': dict(changed=89, replays=89, skipped=7)})
        digest = hashlib.sha256((DIRECTORY/'cdf-fresh.json').read_bytes()).hexdigest()
        self.assertEqual(replay['sources'], {'cdf-fresh.json': digest})
