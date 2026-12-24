from copy import deepcopy
import hashlib
import json
import shlex
import sys
import subprocess
import unittest

import list_shrink_public
from affine_history import measure
from conformance import request
from recheck import cases
import signed_pair_passes
from differential import SALT_ORDER, SIGNED_PAIRS, draw, h
from pair_filter_history import validate
from signed_pair_history import campaign
from test_wide_replay import DIRECTORY, report


MATCHED = {'java', 'kotlin', 'python', 'python-frontend', 'racket'}


def counts(worker, tag, step):
    if step in ('repair', 'replay'):
        return {'exact': 10}
    if worker == 'c' or (worker == 'java' and tag == '-before'):
        return {'worker': 10}
    if step == 'short':
        return {'exact': 10}
    if worker == 'lua':
        return {'worker': 10}
    if tag == '-before':
        return {'python': {'shrink:.choice_nodes': 9, 'exact': 1},
                'python-frontend': {'unreported:.draws': 10},
                'kotlin': {'worker': 10}, 'racket': {'length': 10}}[worker]
    if tag == '-control':
        return {'shrink:.accepted': 8, 'shrink:.choice_nodes': 1, 'exact': 1}
    return {'exact': 10}


class SignedPair(unittest.TestCase):
    def test_histories(self):
        seen = set()
        steps = {'raw', 'short', 'filtered', 'wide', 'replay', 'repair'}
        for seed, suffix in [(1490001, ''), (1490127, '-fresh')]:
            rows, histories, digest = campaign(seed)
            self.assertEqual(len(rows), 10)
            for history in histories:
                seen.update(json.dumps(req, sort_keys=True) for _, req, _ in history)
            for tag in ([suffix] if suffix else ['', '-before', '-control']):
                data = report('signed-pair-history'+tag)
                self.assertEqual((data['seed'], data['examples'], data['sha256']), (seed, rows, digest))
                expected = {'no-transfer'} if tag == '-control' else MATCHED | {'c', 'lua'}
                self.assertEqual(set(data['workers']), expected)
                for worker, groups in data['workers'].items():
                    self.assertEqual(set(groups), steps)
                    for step, group in groups.items():
                        self.assertEqual(group['counts'], counts(worker, tag, step))
            current = report('signed-pair-history'+suffix)['workers']
            for worker, script in [('python', 'worker.py'), ('python-frontend', 'frontend_worker.py')]:
                path = DIRECTORY.parents[1] / 'implementations' / 'python' / script
                command = shlex.join([sys.executable, '-S', str(path)])
                self.assertEqual(measure(command, histories), current[worker])
            public = list_shrink_public.run('signed', seed)
            self.assertEqual(public, report('list-signed-public'+suffix))
            self.assertEqual(public['subsets'], {s: dict(exact=10, total=10) for s in steps})
        self.assertEqual(len(seen), 108)

    def test_transfer(self):
        _, histories, _ = campaign(1490001)
        for history, target in zip(histories[:2], [[0, -6], [5, 9]], strict=True):
            raw, _, filtered, wide, _, _ = history
            _, req, run = filtered
            self.assertEqual(run['result']['draws'], [target])
            self.assertEqual(run['trace'], wide[2]['trace'])
            wrong = deepcopy(run)
            next(e for e in wrong['trace'] if e['phase'] == 'shrink' and
                 e['verdict'] == 'reject')['verdict'] = 'fail'
            with self.assertRaises(ValueError):
                validate(raw[2], wrong, req['program'], req['budget'])

    def test_recheck(self):
        old = report('signed-pair-intermediate')['batches']
        for previous, new in zip(old, report('signed-pair-sweep-1490187')['batches'], strict=True):
            self.assertEqual(previous['inputs'], new['inputs'])
        finding, = old[1]['findings']
        self.assertEqual((finding['occurrences'], finding['difference']['category']),
                         (2, 'shrink:.choice_nodes'))
        self.assertEqual(finding['reduced'], dict(seed=5868043997076835003, budget=8,
            program=dict(kind='list', minimum=2, maximum=2, lo=-15, hi=15, multiple_of=3,
                         fail_at=1, fail_through=6, suppress_filter=True)))
        check = report('signed-pair-recheck')
        self.assertEqual(set(check['workers']), MATCHED)
        sources = {}
        start = 0
        for name, size in [('sweep-1490187', 48), ('sweep-1490397', 48), ('intermediate', 49)]:
            file = 'signed-pair-'+name+'.json'
            sources[file] = dict(start=start, count=size,
                                 sha256=hashlib.sha256((DIRECTORY/file).read_bytes()).hexdigest())
            start += size
        self.assertEqual(check['sources'], sources)
        for scores in check['workers'].values():
            self.assertEqual(scores, {k: dict(matched=v['count'], errors=0, differences=0)
                                      for k,v in sources.items()})

    def test_parent_streams(self):
        for seed in (1490187,1490397,1491187,1491397,1492187,1492397,1493187,1493397):
            count = 40 if seed >= 1493000 else 32 if seed >= 1491000 else 24
            prefix = ('c-pair-sweep' if seed >= 1493000 else 'pass-sweep' if seed >= 1492000 else
                      'lua-signed' if seed >= 1491000 else 'signed-pair-sweep')
            data = report(f'{prefix}-{seed}')
            self.assertEqual(data['seed'], seed)
            self.assertEqual({b['family'] for b in data['batches']}, set(SIGNED_PAIRS))
            for batch in data['batches']:
                family = SIGNED_PAIRS[batch['family']]
                salt = (seed + SALT_ORDER.index(family)*0x9e3779b97f4a7c15) % 2**64
                inputs = []
                def wrap(tc):
                    case = draw(tc, family, salt, vary_budget=True)
                    case['program'].update(kind='list', minimum=2, maximum=2)
                    inputs.append(case)
                h.run(wrap, seed=salt, test_cases=count, phases=[h.Phase.generate],
                      database=None, print_blob=False, suppress_health_check=[h.HealthCheck.too_slow])
                actual = []
                h.run(lambda tc: actual.append(draw(tc, batch['family'], salt, vary_budget=True)),
                      seed=salt, test_cases=count, phases=[h.Phase.generate],
                      database=None, print_blob=False, suppress_health_check=[h.HealthCheck.too_slow])
                self.assertEqual(actual, inputs)
                self.assertEqual(batch['inputs'], inputs)
                if seed == 1491187 and family == 'divisible-window':
                    item, = batch['findings']
                    self.assertEqual((batch['failures'], item['occurrences']), (1, 1))
                    self.assertEqual(item['first']['seed'], 5868043997076835851)
                    self.assertEqual(item['reduced']['seed'], 3355328039777939958)
                    self.assertEqual(item['difference']['category'], 'shrink:.accepted')
                else:
                    self.assertEqual((batch['failures'],batch['findings']), (0,[]))
                self.assertGreater(len({x['budget'] for x in inputs}), 1)

    def test_lua_rerun(self):
        for suffix in ('', '-fresh'):
            original = report('signed-pair-history'+suffix)
            rerun = report('lua-signed-pair-history'+suffix)
            for key in ('seed', 'sha256', 'examples', 'libhegel', 'hegeltest'):
                self.assertEqual(rerun[key], original[key])
            self.assertEqual(rerun['workers'], {'lua': original['workers']['python']})

    def test_filter_removal(self):
        import signed_pair_relax
        seen = set()
        steps = {'relax', 'replay', 'refilter', 'repair'}
        for seed, suffix in [(1490001, ''), (1490127, '-fresh')]:
            rows, histories, digest = signed_pair_relax.campaign(seed)
            self.assertEqual(rows, report('signed-pair-history'+suffix)['examples'])
            for history in histories:
                seen.update(json.dumps(req, sort_keys=True) for _, req, _ in history)
                _, replay, refilter, repair = history
                self.assertEqual([probe[2]['trace'][0]['verdict']
                                  for probe in (replay, refilter, repair)], ['fail', 'reject', 'pass'])
                self.assertEqual(len({req['blob'] for _, req, _ in history[1:]}), 1)
            self.assertEqual(histories[0][0][2]['result']['draws'], [[0, -5]])
            for tag in ([suffix] if suffix else ['', '-before', '-control']):
                data = report('signed-pair-relax'+tag)
                self.assertEqual((data['seed'], data['examples'], data['sha256']), (seed, rows, digest))
                workers = {'lua-reject-as-pass'} if tag == '-control' else MATCHED | {'c', 'lua'}
                self.assertEqual(set(data['workers']), workers)
                for worker, groups in data['workers'].items():
                    self.assertEqual(set(groups), steps)
                    for step, group in groups.items():
                        expected = 'exact'
                        if step == 'refilter' and (worker != 'lua' or tag == '-before'):
                            expected = 'replay:error'
                            if tag == '-control':
                                expected = 'replay:event'
                                self.assertEqual(group['first']['difference']['field'], '.verdict')
                        if step == 'relax' and (worker == 'c' or (worker == 'lua' and tag == '-before')):
                            expected = 'worker'
                        self.assertEqual(group['counts'], {expected: 10})
            public = list_shrink_public.run('relax', seed)
            self.assertEqual(public, report('list-relax-public'+suffix))
            earlier = report('list-relax-public-before'+suffix)
            self.assertEqual(public['subsets'],earlier['subsets'])
            self.assertNotEqual(public['sha256'],earlier['sha256'])
            self.assertEqual(public['subsets'], {s: dict(exact=10, total=10) for s in steps})
        self.assertEqual(len(seen), 72)

    def test_inspection_reports(self):
        data = report('signed-pair-inspection')
        sources = report('signed-pair-recheck')['sources']
        for seed, start, count in [(1491187, 145, 65), (1491397, 210, 64)]:
            file = f'lua-signed-{seed}.json'
            sources[file] = dict(start=start, count=count,
                                 sha256=hashlib.sha256((DIRECTORY/file).read_bytes()).hexdigest())
        self.assertEqual(data['sources'], sources)
        self.assertEqual(set(data['workers']), MATCHED | {'lua', 'c'})
        for worker, groups in data['workers'].items():
            self.assertEqual(groups.keys(), sources.keys())
            for file, row in groups.items():
                n = sources[file]['count']
                errors = n-(3 if n > 50 else 2) if worker == 'c' else 0
                differences = 2 if worker in MATCHED and file == 'lua-signed-1491187.json' else 0
                self.assertEqual((row['matched'],row['errors'],row['differences']),
                                 (n-errors-differences, errors, differences))

    def test_single_pass_regression(self):
        file = 'lua-signed-single-pass.json'
        prior = report('lua-signed-1491187')['batches']
        intermediate = report('lua-signed-single-pass')['batches']
        for a, b in zip(prior, intermediate, strict=True):
            self.assertEqual(a['inputs'], b['inputs'])
        finding, = intermediate[1]['findings']
        self.assertEqual(finding['difference']['category'], 'shrink:.choice_nodes')
        self.assertEqual(finding['reduced']['seed'], 5868043997076835850)
        data = report('signed-pair-single-pass-recheck')
        self.assertEqual(data['sources'], {file: dict(start=0, count=65,
            sha256=hashlib.sha256((DIRECTORY/file).read_bytes()).hexdigest())})
        self.assertEqual(set(data['workers']), MATCHED | {'lua', 'c'})
        for worker, groups in data['workers'].items():
            row = groups[file]
            expected = {'lua': (65,0,0), 'c': (3,62,0)}.get(worker, (63,0,2))
            self.assertEqual((row['matched'],row['errors'],row['differences']), expected)


class SignedPassOrder(unittest.TestCase):
    def test_passes(self):
        seen = set()
        steps = {'sign','inspect','replay','repair'}
        for seed, suffix in [(1492001, ''), (1492127, '-fresh')]:
            rows, histories, digest = signed_pair_passes.campaign(seed)
            for history in histories:
                seen.update(json.dumps(req, sort_keys=True) for _, req, _ in history)
            for tag in ([suffix] if suffix else ['', '-before', '-control']):
                data = report('signed-pair-passes'+tag)
                self.assertEqual((data['seed'], data['examples'], data['sha256']), (seed, rows, digest))
                workers = ({'late-offset','omit-inspection'} if tag == '-control'
                           else MATCHED | {'c','lua'})
                self.assertEqual(set(data['workers']), workers)
                for worker, groups in data['workers'].items():
                    self.assertEqual(set(groups), steps)
                    prior = worker in MATCHED and tag == '-before'
                    for step, group in groups.items():
                        expected = {'exact': 6}
                        if step == 'sign' and (prior or worker == 'late-offset'):
                            expected = {'exact': 5, 'shrink:.accepted': 1}
                        if step == 'inspect' and (prior or worker == 'omit-inspection'):
                            expected = {'shrink:.accepted': 6}
                        if worker == 'c' and step in ('sign','inspect'):
                            expected = {'worker': 6}
                        self.assertEqual(group['counts'], expected)
            current = report('signed-pair-passes'+suffix)['workers']
            for worker, script in [('python','worker.py'), ('python-frontend','frontend_worker.py')]:
                path = DIRECTORY.parents[1] / 'implementations' / 'python' / script
                command = shlex.join([sys.executable, '-S', str(path)])
                self.assertEqual(measure(command, histories), current[worker])
            before = report('list-passes-public-before'+suffix)
            self.assertEqual(before['seed'], seed)
            self.assertEqual({k:g['exact'] for k,g in before['subsets'].items()},
                             dict(sign=5, inspect=0, replay=6, repair=6))
            public = list_shrink_public.run('passes', seed)
            self.assertEqual(public, report('list-passes-public'+suffix))
            self.assertEqual(public['subsets'], {s: dict(exact=6, total=6) for s in steps})
        self.assertEqual(len(seen), 34)

    def test_pass_recheck(self):
        data = report('signed-pair-pass-recheck')
        prior = report('signed-pair-inspection')['sources']
        start = 274
        for name, size in [('lua-signed-single-pass',65), ('pass-sweep-1492187',64),
                           ('pass-sweep-1492397',64)]:
            file = name+'.json'
            prior[file] = dict(start=start, count=size,
                               sha256=hashlib.sha256((DIRECTORY/file).read_bytes()).hexdigest())
            start += size
        self.assertEqual(data['sources'], prior)
        seen = set()
        for file, source in prior.items():
            rows = list(cases(json.loads((DIRECTORY/file).read_bytes()), None))
            self.assertEqual(len(rows), source['count'])
            seen.update(json.dumps(req,sort_keys=True) for _, req in rows)
        self.assertEqual(len(seen), 355)
        self.assertEqual(set(data['workers']), MATCHED | {'c','lua'})
        for worker, groups in data['workers'].items():
            self.assertEqual(groups.keys(), prior.keys())
            for file, row in groups.items():
                n = prior[file]['count']
                matched = (3 if n > 50 else 2) if worker == 'c' else n
                self.assertEqual((row['matched'],row['errors'],row['differences']),
                                 (matched, n-matched, 0))

    def test_rejection_observation(self):
        import signed_pair_relax
        for suffix in ('','-fresh'):
            earlier = report('signed-pair-relax'+suffix)
            observed = report('signed-pair-relax-observed'+suffix)
            for key in ('seed', 'examples', 'sha256', 'hegeltest', 'libhegel'):
                self.assertEqual(observed[key], earlier[key])
            self.assertEqual(set(observed['workers']), MATCHED | {'c','lua'})
            for worker, groups in observed['workers'].items():
                self.assertEqual(groups, earlier['workers']['c' if worker == 'c' else 'lua'])
        packets = dict((name, req) for name, req, _ in signed_pair_relax.probes(
            lo=-9, hi=9, seed=0, budget=7, divisor=2))
        packet = packets['refilter']
        ordinary = dict(packet)
        del ordinary['observe_rejection']
        for script in ('worker.py','frontend_worker.py'):
            path = DIRECTORY.parents[1] / 'implementations' / 'python' / script
            with subprocess.Popen([sys.executable, '-S', str(path)], text=True,
                                  stdin=subprocess.PIPE, stdout=subprocess.PIPE) as worker:
                self.assertIn('error', request(worker, ordinary))
                self.assertIn('error', request(worker, dict(packet, blob='')))
                observed = request(worker, packet)
                self.assertEqual(observed['event']['verdict'], 'reject')
                self.assertEqual(observed['blob'], packet['blob'])
                worker.stdin.close()
                self.assertEqual(worker.wait(), 0)


class SignedPrecision(unittest.TestCase):
    def test_c_rechecks(self):
        for suffix in ('', '-fresh'):
            for law in ('history', 'passes', 'relax'):
                slug = 'signed-pair-'+law
                previous = report(slug+suffix)
                after = report('c-'+slug+suffix)
                for key in ('seed', 'examples', 'sha256', 'hegeltest', 'libhegel'):
                    self.assertEqual(previous[key], after[key])
                self.assertEqual(after['workers'], {'c': previous['workers']['python']
                                 if law != 'relax' else previous['workers']['lua']})

    def test_precision_law(self):
        import signed_pair_precision
        steps = {'raw','rounded','short','filtered','replay','repair'}
        seen = set()
        for seed, suffix in [(1493001,''), (1493127,'-fresh')]:
            rows, histories, digest = signed_pair_precision.campaign(seed)
            self.assertEqual(len(rows), 6)
            for history in histories:
                seen.update(json.dumps(req, sort_keys=True) for _,req,_ in history)
                raw, rounded, short, filtered, replay, repair = history
                _, total = raw[2]['result']['draws'][0]
                self.assertGreater(abs(total), 2**53)
                self.assertNotEqual(total, int(float(total)))
                self.assertEqual(rounded[1]['program']['fail_at'], int(float(total)))
                self.assertEqual(rounded[1]['blob'], replay[1]['blob'])
                self.assertEqual([p[2]['trace'][0]['verdict'] for p in (rounded,replay,repair)],
                                 ['pass','fail','pass'])
                self.assertEqual(filtered[1]['budget'], short[1]['budget']+1)
            self.assertEqual(histories[0][0][2]['result']['draws'], [[0,1-2**58]])
            for tag in ([suffix] if suffix else ['', '-before', '-control']):
                data = report('signed-pair-precision'+tag)
                self.assertEqual((data['seed'],data['examples'],data['sha256']), (seed,rows,digest))
                expected = {'c-round-sum'} if tag == '-control' else MATCHED | {'c','lua'}
                self.assertEqual(set(data['workers']), expected)
                for worker, groups in data['workers'].items():
                    self.assertEqual(set(groups), steps)
                    for step, group in groups.items():
                        counts = {'exact': 6}
                        if tag == '-before' and worker == 'c' and step in ('raw','filtered','short'):
                            counts = {'worker': 6}
                        if tag == '-control' and step in ('raw','filtered'):
                            counts = {'shrink:.accepted': 4, 'shrink:.choice_nodes': 2}
                        self.assertEqual(group['counts'], counts)
            public = list_shrink_public.run('precision', seed)
            self.assertEqual(public, report('list-precision-public'+suffix))
            self.assertEqual(public['subsets'], {k: dict(exact=6,total=6) for k in steps})
        self.assertEqual(len(seen), 66)

    def test_precision_recheck(self):
        data = report('signed-pair-precision-recheck')
        sources = report('signed-pair-pass-recheck')['sources']
        for seed, start in [(1493187,467), (1493397,547)]:
            file = f'c-pair-sweep-{seed}.json'
            sources[file] = dict(start=start, count=80,
                                 sha256=hashlib.sha256((DIRECTORY/file).read_bytes()).hexdigest())
        self.assertEqual(data['sources'], sources)
        seen = {json.dumps(req, sort_keys=True) for file in sources
                for _,req in cases(json.loads((DIRECTORY/file).read_bytes()), None)}
        self.assertEqual(len(seen), 515)
        self.assertEqual(set(data['workers']), MATCHED | {'c','lua'})
        for groups in data['workers'].values():
            self.assertEqual(groups, {k: dict(matched=v['count'],errors=0,differences=0)
                                      for k,v in sources.items()})
