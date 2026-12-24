"""Preserve a nonzero low-bit pattern while shrinking from a distant endpoint."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign


def examples(seed, compact=False):
    if seed == 0 and not compact:
        return [dict(origin=0, width=2**30, sign=1, bits=8, seed=1036, residue=119)]
    rows = []

    def draw(tc):
        bits = tc.draw(ref.g.integers(4, 8 if compact else 12))
        width = 2**tc.draw(ref.g.integers(14, 16) if compact else ref.g.integers(20, 36)) + tc.draw(ref.g.integers(-5,5))
        origin = tc.draw(ref.g.integers(2, 1000)) + [0, 2**53, 2**60, 0][len(rows)//2]
        sign = (-1,1)[len(rows)%2]
        inner = tc.draw(ref.g.integers(0,2**32-1))
        lo, hi = sorted([sign*origin, sign*(origin+width)])
        x, = ref.record(dict(kind='integer',lo=lo,hi=hi), inner, budget=1)['trace'][0]['draws']
        distance = x*sign-origin
        residue = distance % (1<<bits)
        tc.assume(residue > 2 and (distance>>bits).bit_count() >= 2)
        tc.assume(all(r['seed'] != inner for r in rows))
        rows.append(dict(origin=origin, width=width, sign=sign, bits=bits, seed=inner, residue=residue))

    ref.h.run(draw, seed=seed, test_cases=8, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    return rows


def probes(origin, width, sign, bits, seed, residue):
    lo, hi = sorted([sign*origin, sign*(origin+width)])
    d = 1<<bits
    baseline = None
    for name, factor in [('mask',1), ('reverse', -(2**193+1))]:
        lower, upper = sorted((0,(width-residue)*factor))
        p = dict(kind='affine', lo=lo, hi=hi, scale=sign*factor,
                 offset=-(origin+residue)*factor, multiple_of=d, fail_at=lower, fail_through=upper)
        run = ref.record(p, seed, budget=1)
        blob = run['result']['blob']
        if run['result']['draws'] != [0]:
            raise ValueError('missed least failing distance')
        if baseline is not None:
            expected = [dict(e,draws=[e['draws'][0]*factor]) for e in baseline['trace']]
            if expected != run['trace'] or baseline['result']['blob'] != blob:
                raise ValueError('reversing the projection changed the search')
        baseline = run
        best = None
        rejected = masked = 0
        for event in run['trace']:
            if event['phase'] == 'unreported':
                continue
            node, = event['choice_nodes']
            distance = node['value']*sign-origin
            verdict = 'fail' if distance % d == residue else 'reject'
            if (not 0 <= distance <= width or event['verdict'] != verdict
                    or event['draws'] != [(distance-residue)*factor]
                    or node['constraints'] != dict(min_value=lo,max_value=hi,weights=None,shrink_towards=0)):
                raise ValueError('incorrect distance, verdict or choice constraints')
            if event['phase'] == 'generate':
                best = distance
            if event['phase'] == 'shrink':
                rejected += verdict == 'reject'
                if event['accepted']:
                    if verdict != 'fail' or distance >= best:
                        raise ValueError('invalid adoption')
                    masked += distance == best - (1 << (best.bit_length()-1))
                    best = distance
        if best != residue or not rejected or not masked:
            raise ValueError(('missed mask or rejection', seed, best, residue, masked))
        yield name, dict(program=p,seed=seed,budget=1),run
        for op, q, result in [('replay',p,'fail'), ('repair',dict(p,fail_at=1,fail_through=d),'pass')]:
            oracle_check(q, seed, blob, [0] if result == 'fail' else None)
            event = dict(run['trace'][-1],verdict=result)
            yield name+'_'+op, dict(program=q,op='replay',blob=blob),dict(trace=[event],result=dict(blob=blob))


def campaign(seed, compact=False):
    rows = examples(seed, compact)
    if len(rows) != (1 if seed == 0 and not compact else 8):
        raise ValueError('incomplete masked histories')
    cases = [[(n,ref.encode(q),ref.encode(r)) for n,q,r in probes(**row)] for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1505101, __doc__)
