"""Move filtered failure windows away from zero across the sampler's width switch."""
import hashlib
import json

from affine_history import ref, run_campaign
from filtered_history import probes


def programs(seed):
    rows = []

    def generate(tc):
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        scale = tc.draw(ref.g.sampled_from([3, 5, 7]))
        width = tc.draw(ref.g.sampled_from([31, 127, 255, 256, 257, 4095]))
        radius = tc.draw(ref.g.integers(1, width-1))
        bound = tc.draw(ref.g.integers(2, width//2))
        parity = tc.draw(ref.g.integers(0, 1))
        budget = tc.draw(ref.g.integers(4, 18))
        # Cycle through both signs at each magnitude even under rejection.
        index = len(rows)
        sign = (-1, 1)[index % 2]
        center = sign * 2**(16, 31, 52, 53, 55, 62)[index//2]
        lo = center-radius
        hi = lo+width
        a, b = (lo+bound, hi) if sign > 0 else (lo, hi-bound)
        p = dict(kind='affine', lo=lo, hi=hi, scale=1, offset=parity, multiple_of=2,
                 fail_at=a+parity, fail_through=b+parity)
        trace = ref.record(p, inner, budget=budget)['trace']
        gen = [e for e in trace if e['phase'] == 'generate']
        shrink = [e for e in trace if e['phase'] == 'shrink']
        valid = sum(e['verdict'] != 'reject' for e in gen)
        tc.assume(3 <= valid < len(gen) and gen[-1]['verdict'] == 'fail')
        tc.assume(any(e['accepted'] for e in shrink) and any(e['verdict'] == 'reject' for e in shrink))
        rows.append(dict(program=p, seed=inner, budget=valid, scale=scale))

    ref.h.run(generate, seed=seed, test_cases=12, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 12:
        raise ValueError('missing signed intervals')
    return rows


def campaign(seed):
    rows = programs(seed)
    histories = [[(name, ref.encode(q), ref.encode(expected))
                  for name, q, expected in probes(**row)] for row in rows]
    return rows, histories, hashlib.sha256(json.dumps(histories, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1501001, __doc__)
