"""Move a complete one-sided search across raw integer widths."""
import hashlib
import json

from affine_history import probes, ref, run_campaign

BITS = (190, 191, 255, 511, 1024, 1086)


def interval(sign, origin, width):
    lo, hi = sorted((sign*origin, sign*(origin+width)))
    return dict(kind='integer', lo=lo, hi=hi)


def examples(seed):
    rows = []

    def draw(tc):
        bits = BITS[len(rows)//2]
        sign = (-1,1)[len(rows)%2]
        width = tc.draw(ref.g.sampled_from([255,256,257,2**16+1,2**32-1]))
        origin = 2**bits + tc.draw(ref.g.integers(1,999))
        budget = tc.draw(ref.g.integers(3,10))
        inner = tc.draw(ref.g.integers(0,2**32-1))
        gap = tc.draw(ref.g.integers(1,5))
        scale = tc.draw(ref.g.sampled_from([-9,-1,3,7]))
        run = ref.record(interval(sign,origin,width), inner, budget=budget)
        ds = [sign*e['draws'][0]-origin for e in run['trace']]
        tc.assume(gap < ds[-1] < width-1 and all(not ds[-1]-gap <= v <= ds[-1] for v in ds[:-1]))
        tc.assume(all(r['seed'] != inner for r in rows))
        rows.append(dict(bits=bits,sign=sign,origin=origin,width=width,budget=budget,
                         seed=inner,gap=gap,scale=scale,distance=ds[-1]))

    ref.h.run(draw, seed=seed, test_cases=2*len(BITS), database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 2*len(BITS):
        raise ValueError('missing width or sign')
    return rows


def history(sign, origin, width, seed, budget, gap, scale, distance, bits):
    # Translate only the origin. Neither interval contains a landmark or
    # diffuse power, so the random stream must produce the same distances.
    expected = None
    for prefix, base in [('near',2**160+origin-2**bits), ('far',origin)]:
        p = interval(sign,base,width)
        a,b = sorted(sign*(base+d) for d in (distance-gap,distance))
        steps = list(probes(seed, p['lo'], p['hi'], a, b, budget, scale, -scale*sign*base))
        raw = steps[0][2]
        events = []
        for e in raw['trace']:
            x, = e['draws']
            d = sign*x-base
            if not 0 <= d <= width or e['verdict'] != ('fail' if distance-gap <= d <= distance else 'pass'):
                raise ValueError('bad translated verdict')
            if e['choice_nodes'] is not None:
                node, = e['choice_nodes']
                if node['value'] != ref.encode(x) or node['constraints'] != ref.encode(dict(min_value=p['lo'],max_value=p['hi'],
                                                                     weights=None,shrink_towards=0)):
                    raise ValueError('wrong raw node')
            events.append((d,e['phase'],e['verdict'],e.get('accepted')))
        if expected is not None and expected != events:
            raise ValueError('translation changed search')
        expected = events
        for name,q,r in steps:
            yield prefix+'_'+name,q,r

    # A large span must exercise an interior offset requiring several
    # random bytes, independently of the narrow search above.
    p = interval(sign,origin,2**(bits-1)-1)
    run = ref.record(p,seed,budget=budget+16)
    offsets = [sign*e['draws'][0]-origin for e in run['trace']]
    if not any(2**24 <= d < 2**(bits-1)-2 for d in offsets):
        raise ValueError('no multibyte offset')
    yield 'span', dict(program=p,seed=seed,budget=budget+16),run


def campaign(seed):
    rows = examples(seed)
    cases = [[(name,ref.encode(q),ref.encode(r)) for name,q,r in history(**row)] for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1507101, __doc__)
