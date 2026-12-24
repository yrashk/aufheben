"""Separate raw signed capacity from projection and replay width."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign


def campaign(seed):
    if seed:
        raise ValueError('fixed seed zero')
    steps = []
    for width in (192,1088):
        edge = 1 << (width-1)
        for sign, x in [('low',-edge),('high',edge-1)]:
            for side in ('inside','outside'):
                raw = x if side == 'inside' else x + (1 if x > 0 else -1)
                name = f'{sign}_{width}_{side}'
                p = dict(kind='integer',lo=raw,hi=raw,fail_at=raw)
                result = ref.record(p,seed,budget=1)
                if result['result']['draws'] != [raw] or any(
                        e['draws'] != [raw] or e['verdict'] != 'fail' for e in result['trace']):
                    raise ValueError(name)
                steps.append((name,dict(program=p,seed=seed,budget=1),result))
                blob = result['result']['blob']
                for suffix, q, verdict in [('_replay',p,'fail'),('_repair',dict(p,fail_at=raw+1),'pass')]:
                    oracle_check(q, seed, blob, [raw] if verdict == 'fail' else None)
                    event = dict(result['trace'][-1], verdict=verdict)
                    steps.append((name+suffix,dict(program=q,op='replay',blob=blob),
                                  dict(trace=[event],result=dict(blob=blob))))
    cases = [[(name,ref.encode(q),ref.encode(r)) for name,q,r in steps]]
    return [dict(seed=seed)],cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 0, __doc__)
