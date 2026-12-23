"""Replay fixed lists with a moving consumption boundary and sum window."""
import argparse
import base64
from concurrent.futures import ThreadPoolExecutor
from functools import lru_cache
import hashlib
import json
from pathlib import Path
import shlex
import subprocess

from conformance import request
from counted_replay import oracle_check
from mixed_campaign import payload
from pair_replay import body
from recheck import replay_difference
from wide_replay import envelope
import reference as ref

SEED = 8421831


def examples(seed=SEED, count=15, boundaries=True):
    rows = []
    for n in (range(2, 11) if boundaries else ()):
        hi = (2, 127, 128, 255)[n % 4]
        rows.append(dict(xs=[(i*53+1) % hi for i in range(n-1)] + [hi], cut=n-1))

    def draw(tc):
        hi = tc.draw(ref.g.integers(2, 255))
        n = tc.draw(ref.g.integers(2, 10))
        prefix = tc.draw(ref.g.lists(ref.g.integers(0, hi-1), min_size=n-1, max_size=n-1))
        rows.append(dict(xs=prefix+[hi], cut=tc.draw(ref.g.integers(1, n-1))))

    ref.h.run(draw, seed=seed, test_cases=count, database=None, phases=[ref.h.Phase.generate])
    return rows


@lru_cache(None)
def canonical(xs):
    # Reproduction exposes no new recording. Ask the pinned writer to save
    # exactly this sequence using a tuple of singleton integer generators.
    generator = ref.g.tuples(*(ref.g.integers(x, x) for x in xs))
    result = ref.record(dict(kind='list'), 0, generator=generator, fail_always=True, budget=1)['result']
    if result['draws'] != [xs] or payload(result['blob']) != body(xs):
        raise ValueError('singleton tuple changed the recording')
    return result['blob']


def probes(xs, cut):
    hi, n = xs[-1], len(xs)
    total = sum(xs)
    p = dict(kind='list', lo=0, hi=hi, minimum=n, maximum=n, fail_at=total)
    prefix = dict(p, minimum=cut, maximum=cut, hi=hi-1, fail_at=sum(xs[:cut]))
    original = body(xs)
    # Replace the last integer by a Boolean. Moving the boundary over this
    # one record makes the same bytes incompatible.
    other = original[:4] + body(xs[:-1])[4:] + b'\x01\x01'
    for name, program, data, verdict in (
        ('full', p, original, 'fail'),
        ('prefix', prefix, original, 'fail'),
        ('empty', dict(p, minimum=0, maximum=0, fail_at=0), original, 'fail'),
        ('raised', dict(p, fail_at=total+1), original, 'pass'),
        ('above', dict(p, fail_at=0, fail_through=total-1), original, 'pass'),
        ('unused', prefix, other, 'fail'),
        ('wrong-kind', p, other, None),
        ('short', p, body(xs[:-1]), None),
        ('narrow', dict(p, hi=hi-1), original, None),
    ):
        taken = xs[:program['minimum']]
        expected = None
        if verdict:
            constraints = dict(min_value=0, max_value=program['hi'], weights=None, shrink_towards=0)
            nodes = [dict(type='integer', value=x, was_forced=False, constraints=constraints) for x in taken]
            event = dict(phase='final', verdict=verdict, draws=[taken], choice_nodes=nodes)
            expected = dict(trace=[event], result=dict(blob=canonical(tuple(taken))))
        for compressed in (False, True):
            blob = envelope(data, compressed)
            oracle_check(program, 0, blob, [taken] if verdict == 'fail' else None)
            yield name, dict(op='replay', program=program, blob=blob), expected


def measure(command, rows):
    groups = {}
    with subprocess.Popen(shlex.split(command), text=True, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as worker:
        for index, variants in enumerate(rows):
            supported = set()
            for name, req, expected in variants:
                group = groups.setdefault(name, dict(matched=0, different=0, untested=0))
                form = blob_kind(req)
                if expected is None and form not in supported:
                    group['untested'] += 1
                    continue
                answer = request(worker, req)
                if expected is None:
                    diff = None if answer.get('error') else dict(category='accepted')
                else:
                    diff = replay_difference(expected, answer, exact_blob=True)
                    if name == 'full' and not diff:
                        supported.add(form)
                if diff:
                    group['different'] += 1
                    group.setdefault('first', dict(index=index, input=blob_kind(req), difference=diff))
                else:
                    group['matched'] += 1
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(command)
    return groups


def blob_kind(req):
    return 'zlib' if base64.b64decode(req['blob'])[0] else 'raw'


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--fresh', action='store_true', help='run only the disjoint generated holdout')
    args = parser.parse_args()
    if len(dict(args.worker)) != len(args.worker):
        parser.error('duplicate worker')
    seed = 8422399 if args.fresh else SEED
    # Hegel starts each campaign with the same minimal example [0, 2].
    cases = examples(seed, 25, False)[1:] if args.fresh else examples()
    rows = [list(probes(**case)) for case in cases]
    report = dict(seed=seed, cases=cases, hegeltest=ref.h.__version__, libhegel=ref.h._native.version(),
                  revision=subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip(),
                  sha256=hashlib.sha256(json.dumps(rows, sort_keys=True).encode()).hexdigest(), workers={})
    with ThreadPoolExecutor(max_workers=5) as pool:
        jobs = {k: pool.submit(measure, cmd, rows) for k, cmd in args.worker}
        for key, job in jobs.items():
            groups = report['workers'][key] = job.result()
            print(key, sum(g['matched'] for g in groups.values()), '/', sum(map(len, rows)), flush=True)
    args.out.write_text(json.dumps(report, indent=2)+'\n')
