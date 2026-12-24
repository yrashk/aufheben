"""Inspect a stalled coordinate or flip a sign before lowering both distances."""
import hashlib
import json

from affine_history import ref, run_campaign
from mixed_campaign import payload
from pair_filter_history import body, program, replays


# Seed and domain witnesses for two different orders of operations.
SIGN = [(2,5,10), (2,7,142), (2,9,88), (2,10,100), (2,12,31),
        (2,15,43), (2,19,358), (2,24,188)]
INSPECT = [(3,15,9), (4,20,18), (5,25,102), (7,35,136), (3,17,9), (5,31,147)]


def examples(seed):
    rows = []

    def draw(tc):
        row = {}
        for name, choices in [('sign', SIGN), ('inspect', INSPECT)]:
            available = [c for c in choices if all(old[name]['program']['hi'] != c[1] for old in rows)]
            d, bound, inner = tc.draw(ref.g.sampled_from(available))
            p = dict(program(bound, -bound), multiple_of=d, suppress_filter=True,
                     fail_at=tc.draw(ref.g.integers(1,d)),
                     fail_through=tc.draw(ref.g.integers(2*d,3*d-1)))
            req = dict(program=p, seed=inner, budget=tc.draw(ref.g.integers(3,12)))
            row[name] = req
        rows.append(row)

    ref.h.run(draw, seed=seed, test_cases=6, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 6:
        raise ValueError('missing pass histories')
    return rows


def validate(name, req, run):
    p = req['program']
    d = p['multiple_of']
    best = None
    observed = False
    events = run['trace']
    for i, e in enumerate(events):
        if e['verdict'] == 'interrupted':
            continue
        x,y = e['draws'][0]
        total = x+y
        expected = 'reject' if total%d else 'fail' if total in (d,2*d) else 'pass'
        if e['verdict'] != expected:
            raise ValueError('wrong sum verdict')
        if e['phase'] == 'generate' and expected == 'fail':
            best = [x,y]
        if e['phase'] != 'shrink':
            continue
        following = events[i+1]
        if name == 'sign' and best == [-x,y] and x > 0 and e['accepted']:
            observed |= following.get('accepted', False) and following['draws'] == [[x-1,y-1]]
        if name == 'inspect' and best == [x-1,y] and x < 0 and expected == 'reject':
            observed |= following.get('accepted', False) and following['draws'] == [[x,y-1]]
        if e['accepted']:
            best = [x,y]
    if not observed:
        raise ValueError(('missing paired move', name, req))
    if best != [0,d] or run['result']['draws'] != [best] or payload(run['result']['blob']) != body(best):
        raise ValueError('wrong minimum or tape')


def probes(row):
    for name, req in row.items():
        p = req['program']
        run = ref.record(p, req['seed'], budget=req['budget'])
        validate(name, req, run)
        yield name, req, run
        if name == 'inspect':
            d = p['multiple_of']
            yield from replays(dict(p, fail_at=d), req['seed'], run, d)


def campaign(seed):
    rows = examples(seed)
    histories = [list(probes(row)) for row in rows]
    return rows, histories, hashlib.sha256(json.dumps(histories, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1492001, __doc__)
