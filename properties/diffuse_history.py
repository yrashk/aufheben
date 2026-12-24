"""Remove the first diffuse landmark and check the same random draw."""
import base64
import hashlib
import json

from affine_history import ref, run_campaign
from filtered_precision_history import probes as precision_probes


def without_landmark(p, seed, count):
    # Keep every case, including ones rejected by the filtered property.
    q = dict(p, hi=65534, multiple_of=1, fail_at=65536, fail_through=65536)
    run = ref.record(q, seed, budget=count)
    if len(run['trace']) != count or run['result'] != {'status': 'pass'}:
        raise ValueError('lost the unfiltered case index')
    return 'absent', dict(program=q, seed=seed, budget=count), run


def programs(seed):
    rows = []

    def draw(tc):
        width = tc.draw(ref.g.sampled_from([257, 258, 511, 1024, 4095, 8191, 32767]))
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        distance = tc.draw(ref.g.integers(4, width//3))
        budget = tc.draw(ref.g.integers(4, 18))
        scale = tc.draw(ref.g.sampled_from([1, 3, 5, 7]))
        shift = tc.draw(ref.g.sampled_from([-1, 1])) * (2**55 + 6)
        p = dict(kind='affine', lo=65535-width, hi=65535, scale=1, offset=1,
                 multiple_of=2, fail_at=65536-distance, fail_through=65536)
        run = ref.record(p, inner, budget=budget)
        gen = [e for e in run['trace'] if e['phase'] == 'generate']
        valid = sum(e['verdict'] != 'reject' for e in gen)
        tc.assume(3 <= valid < len(gen) and gen[-1]['draws'] == [65536])
        tc.assume(any(e.get('accepted') for e in run['trace']))
        tc.assume(any(e['phase'] == 'shrink' and e['verdict'] == 'reject' for e in run['trace']))
        # A high endpoint draw would follow the endpoint down by one.
        peer = without_landmark(p, inner, len(gen))[2]
        tc.assume(peer['trace'][-1]['draws'][0] < 65532)
        tc.assume(all((r['seed'], r['program']['lo']) != (inner, p['lo']) for r in rows))
        rows.append(dict(program=p, seed=inner, budget=valid, scale=scale, shift=shift))

    ref.h.run(draw, seed=seed, test_cases=10, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 10:
        raise ValueError('missing diffuse witnesses')
    return rows


def probes(row):
    steps = list(precision_probes(row))
    for name, _, run in steps:
        if name not in ('positive', 'negative'):
            continue
        gen = [e for e in run['trace'] if e['phase'] == 'generate']
        if gen[-1]['choice_nodes'][0]['value'] != 65535:
            raise ValueError('missing upper landmark')
        raw = run['trace'][-1]['choice_nodes'][0]['value']
        expected = bytes.fromhex('0001000000000a03000000') + raw.to_bytes(3, 'little', signed=True)
        if not 32768 <= raw < 65535 or base64.b64decode(run['result']['blob']) != expected:
            raise ValueError('missing positive sign extension')
        if name == 'positive':
            absent = without_landmark(row['program'], row['seed'], len(gen))
            if absent[2]['trace'][-1]['choice_nodes'][0]['value'] >= 65531:
                raise ValueError('ambiguous endpoint draw')
            yield absent
    yield from steps


def campaign(seed):
    rows = programs(seed)
    histories = [list(probes(row)) for row in rows]
    return rows, histories, hashlib.sha256(json.dumps(histories, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1495001, __doc__)
