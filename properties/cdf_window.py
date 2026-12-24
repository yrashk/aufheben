"""Move through the uniform cutoff and shrink the first distinguishing draw."""
import hashlib
import json
import math

from affine_history import probes, ref, run_campaign


def mass(lo, hi):
    def outer(x):
        z = math.log2(1+abs(x))/13
        return 0.5 + math.copysign(0.5, x)*(z/math.sqrt(2+z*z))
    return (outer(hi+0.5)-outer(lo-0.5))*1.5128493557095921


def window(lo, sign, size, seed, budget):
    a, b = sorted((sign*lo, sign*(lo+size-1)))
    p = dict(kind='integer', lo=a, hi=b)
    result = ref.record(p, seed, budget=budget)
    offsets = [e['draws'][0]-a for e in result['trace']]
    if len(offsets) != budget or any(not 0 <= v < size for v in offsets):
        raise ValueError('wrong generation path')
    return (dict(program=p, seed=seed, budget=budget), result), offsets


def histories(seed, *, first_bit=44):
    rows, cases = [], []

    def draw(tc):
        i = len(rows)
        sign = (-1, 1)[i%2]
        bits = first_bit+i//2
        origin = 2**bits+seed%100000+tc.draw(ref.g.integers(100000, 2000000))
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        budget = tc.draw(ref.g.integers(3, 10))
        factor = tc.draw(ref.g.sampled_from([-5, -1, 3, 7]))
        shift = tc.draw(ref.g.integers(-20, 20))
        gap = tc.draw(ref.g.integers(1, 4))
        # Estimate the cutoff from the local slope, then check both masses.
        limit = 1e-13*(2+(bits/13)**2)**1.5*13*math.log(2)*origin/1.5128493557095921
        margin = tc.draw(ref.g.integers(2, 12))/100
        sizes = [int(limit*(1-margin)), int(limit*(1+margin))]
        steps = []
        for size, name in zip(sizes, ('uniform', 'inverse'), strict=True):
            run, offsets = window(origin, sign, size, inner, budget)
            far, translated = window(2**61+origin, sign, size, inner, budget)
            q, _ = run
            lo, hi = q['program']['lo'], q['program']['hi']
            if (mass(lo, hi) < 1e-13) != (name == 'uniform'):
                raise ValueError('cutoff not bracketed')
            if name == 'uniform':
                if offsets != translated:
                    raise ValueError('translation changed uniform draws')
                tc.assume(any(1 < v < size-2 for v in offsets))
                steps.extend([('uniform', *run), ('translated', *far)])
            else:
                tc.assume(offsets[-1] != translated[-1] and 1 < offsets[-1] < size-2)
                steps.append(('control', *far))
        x = lo+offsets[-1]
        if first_bit >= 53:
            # An inverse draw lies on the binary64 grid. Its integer shrink need not.
            minimum = x - sign * gap
            tc.assume(float(minimum) != minimum)
        a, b = sorted((x, x-sign*gap))
        tc.assume(lo <= a <= b <= hi and all(not a <= lo+v <= b for v in offsets[:-1]))
        rows.append(dict(seed=inner, sizes=sizes, budget=budget, lo=lo, hi=hi, a=a, b=b,
                         scale=factor, offset=shift))
        cases.append(steps)

    ref.h.run(draw, seed=seed, test_cases=14, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 14:
        raise ValueError('missing cutoff schedules')
    for row, steps in zip(rows, cases, strict=True):
        args = {k: v for k, v in row.items() if k != 'sizes'}
        steps.extend(probes(**args))
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(histories, 1502107, __doc__)
