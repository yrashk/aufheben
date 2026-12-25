"""Measure what a float consumes through an integer and Boolean suffix."""
import hashlib
import json

from affine_history import run_campaign
from float_transfer import stale
from mixed_campaign import generator, reference
import oracle
import reference as ref


def examples(seed):
    rows = []
    def draw(tc):
        rows.append(dict(exponent=tc.draw(ref.g.integers(-100, 100)),
                         ceiling=tc.draw(ref.g.integers(25, 35)),
                         limit=tc.draw(ref.g.integers(50, 200)),
                         seed=tc.draw(ref.g.integers(0, 2**63-1)),
                         budget=tc.draw(ref.g.sampled_from([3, 4, 9, 10, 11, 12, 32]))))
    ref.h.run(draw, seed=seed, test_cases=12, database=None, phases=[ref.h.Phase.generate])
    if len(rows) != 12:
        raise ValueError('missing float stream histories')
    return rows


def sample(name, width, lo, hi, limit, seed, budget):
    p = dict(kind='tuple', parts=[dict(kind='float', width=width, lo=lo, hi=hi),
                                  dict(kind='integer', lo=0, hi=limit), dict(kind='boolean')])
    run = ref.record(p, seed, budget=budget, generator=generator(p), phases=(ref.h.Phase.generate,))
    if run['result'] != dict(status='pass') or len(run['trace']) != budget:
        raise ValueError((name, run))
    for e in run['trace']:
        oracle.normalize_floats(e)
        e['draws'] = oracle.portable(e['draws'])
        nodes = e['choice_nodes']
        x, n, bit = e['draws'][0]
        oracle.validate_float(p['parts'][0], dict(e, draws=[x], choice_nodes=nodes[:1]))
        if ([node['type'] for node in nodes] != ['float','integer','boolean']
                or any(node['was_forced'] for node in nodes)
                or not 0 <= n <= limit or nodes[1]['value'] != n or nodes[2]['value'] is not bit):
            raise ValueError((name, e))
    return name, dict(program=p, seed=seed, budget=budget), ref.encode(run)


def probes(exponent, ceiling, limit, seed, budget):
    lo = 2.0**exponent
    hi = lo * (1 + 2.0**-23)
    single = sample('single', 32, lo, lo, limit, 0, 1)
    adjacent = sample('adjacent', 32, lo, hi, limit, 0, 1)
    longer = sample('longer', 32, lo, hi, limit, 0, budget)
    yield single
    yield adjacent
    yield longer
    yield sample('fresh', 32, lo, hi, limit, seed, budget)
    a, b = [step[2]['trace'][0] for step in (single, adjacent)]
    if (a['draws'] != b['draws'] or not lo < b['choice_nodes'][0]['value'] < hi
            or longer[2]['trace'][1] != b or longer[2]['trace'][0]['draws'][0][1:] != [0, False]):
        raise ValueError('expected a hidden narrow collision after the simplest case')

    _, req, _ = adjacent
    event, blob = reference(req)
    if event['draws'] != b['draws'] or event['choice_nodes'] != b['choice_nodes']:
        raise ValueError('failure changed the first draw')
    replay = ('replay', dict(op='replay', program=req['program'], blob=blob),
              dict(trace=[dict(b, verdict='fail', phase='final')], result=dict(blob=blob)))
    yield replay
    yield stale('tighten', replay, 0, hi=lo)

    # Seed 109 selects half-integers. Only the lower floor admits one at width 32.
    last = 2.0**23 - 0.5
    def half(name, width, floor):
        return sample(name, width, floor, 2.0**ceiling, limit, 109, 1)
    left = half('last_half', 32, last)
    right = half('fallback', 32, last+0.5)
    wide = half('wide', 64, last+0.5)
    x, y, z = [step[2]['trace'][0] for step in (left, right, wide)]
    if (x['choice_nodes'][0]['value'] != last or z['choice_nodes'][0]['value'] % 1 != 0.5
            or y['choice_nodes'][0]['value'] % 1 == 0.5
            or x['draws'][0][1:] != z['draws'][0][1:] or x['draws'][0][1:] == y['draws'][0][1:]):
        raise ValueError(('missing half-integer fallback', x, y, z))
    yield left
    yield right
    yield wide


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1585101, __doc__)
