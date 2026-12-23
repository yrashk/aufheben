"""Shrink a pair, then change its formulas and failure window on the same tape."""
import argparse
import base64
import hashlib
import json
from pathlib import Path
import shlex
import subprocess
import zlib

from conformance import difference, request
from mapped_products import validate
from mixed_campaign import payload
from pair_replay import body as integer_records
import reference as ref


def schedules(seed, count):
    rows = []

    def draw(tc):
        rows.append((tc.draw(ref.g.integers(0, 2**32-1)), tc.draw(ref.g.sampled_from([16, 24, 32])),
                     tc.draw(ref.g.sampled_from([-5, -2, 1, 3])), tc.draw(ref.g.integers(-8, 8)),
                     tc.draw(ref.g.integers(1, 3)), tc.draw(ref.g.booleans())))

    ref.h.run(draw, seed=seed, test_cases=count, database=None, print_blob=False,
              phases=[ref.h.Phase.generate])
    return rows


def samples(fresh=False):
    cases = [(42, 20, 2, 1, 2, False), *schedules(1473101, 16)]
    if fresh:
        cases.extend((seed ^ 1473217, *args) for seed, *args in schedules(1473217, 12))
    return [history(*case) for case in cases]


def program(scale, offset, nested, threshold):
    field = dict(kind='affine', lo=-9, hi=9, scale=scale, offset=offset)
    second = dict(kind='tuple', parts=[field]) if nested else field
    return dict(kind='tuple', parts=[field, second], fail_at=threshold)


def pair(x, y, nested):
    return (x, (y,) if nested else y)


def history(seed, budget, a, b, start, nested):
    p = program(a, b, nested, pair(abs(a)*start+b, b+abs(a), nested))
    run = ref.record(p, seed, budget=budget)
    trace = run['trace']
    validate(p, [r for r in trace if r['phase'] != 'unreported' and r['verdict'] != 'interrupted'])
    if run['result']['status'] != 'fail' or trace[-1]['phase'] != 'final':
        raise ValueError('did not reach failure')
    raw = [node['value'] for node in trace[-1]['choice_nodes']]
    blob = run['result']['blob']
    if payload(blob) != integer_records(raw):
        raise ValueError('tape must contain both raw inputs')
    sign = 1 if a > 0 else -1
    if raw != [sign*start, sign] or trace[-1]['draws'] != [p['fail_at']]:
        raise ValueError('did not shrink to the first failing pair')
    return dict(seed=seed, budget=budget, program=p, blob=blob, raw=raw,
                attempts=sum(row['phase'] == 'shrink' for row in trace),
                accepted=sum(row.get('accepted', False) for row in trace),
                digest=hashlib.sha256(json.dumps(trace, sort_keys=True).encode()).hexdigest())


def variants(row):
    p, blob = row['program'], row['blob']
    nested = p['parts'][1]['kind'] == 'tuple'
    x, y = row['raw']
    a, b = (p['parts'][0][k] for k in ('scale', 'offset'))
    for name, scale, offset in [('original', a, b), ('reverse', -a, b+1), ('constant', 0, b)]:
        value = pair(scale*x+offset, scale*y+offset, nested)
        q = program(scale, offset, nested, value)
        if name == 'original':
            q = p
        yield name, q, blob, value, 'fail'
        if name == 'reverse':
            compressed = base64.b64encode(b'\x01'+zlib.compress(payload(blob))).decode()
            yield 'compressed', q, compressed, value, 'fail'
            yield 'raised', dict(q, fail_at=pair(value[0], scale*y+offset+1, nested)), blob, value, 'pass'
            yield 'below', dict(q, fail_at=(), fail_through=pair(value[0], scale*y+offset-1, nested)), blob, value, 'pass'
            yield 'window', dict(q, fail_at=(), fail_through=value), blob, value, 'fail'
    yield 'short', p, base64.b64encode(b'\0'+integer_records([x])).decode(), None, 'error'


def compare(worker, row):
    complete = False
    for name, p, blob, value, verdict in variants(row):
        got = request(worker, dict(op='replay', program=p, blob=blob))
        if verdict == 'error':
            yield name, ('full tape unsupported' if not complete else None if 'error' in got else 'accepted a short tape')
            continue
        nodes = [dict(type='integer', value=x, was_forced=False,
                      constraints=dict(min_value=-9, max_value=9, shrink_towards=0, weights=None))
                 for x in row['raw']]
        event = dict(phase='final', draws=[value], choice_nodes=nodes, verdict=verdict)
        diff = difference(json.loads(json.dumps(event)), got.get('event'))
        if not diff and payload(got['blob']) != payload(row['blob']):
            diff = 'changed raw choices'
        if name == 'original':
            complete = not diff and 'error' not in got
        yield name, got.get('error') or diff


def campaign(rows, command):
    results = {}
    with subprocess.Popen(shlex.split(command), stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          text=True) as worker:
        for i, row in enumerate(rows):
            for name, diff in compare(worker, row):
                score = results.setdefault(name, dict(matched=0))
                if diff:
                    score.setdefault('first', dict(index=i, difference=diff))
                else:
                    score['matched'] += 1
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(command)
    return results


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    rows = samples(fresh=True)
    results = {k: campaign(rows, cmd) for k, cmd in args.worker}
    args.out.write_text(json.dumps(dict(hegeltest=ref.h.__version__, libhegel=ref.h._native.version(),
                                       revision=subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip(),
                                       histories=rows, workers=results), indent=2)+'\n')
