"""Cross a signed divisor boundary without changing the recorded raw integer."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign


def campaign(seed):
    if seed != 0:
        raise ValueError('fixed regression requires seed zero')
    steps = []
    for raw, label in [(0, 'zero'), (-1, 'negative'), (1, 'positive')]:
        blob = None
        for bits in (127, 191):
            for delta, side in [(-1,'inside'), (0,'outside')]:
                d = 2**bits + delta
                y = raw*d
                p = dict(kind='affine', lo=raw, hi=raw, scale=d if raw else 1,
                         offset=0, multiple_of=d, fail_at=y, fail_through=y)
                stem = f'{label}_{bits}_{side}'
                run = ref.record(p, seed, budget=1)
                if blob is None:
                    blob = run['result']['blob']
                if (run['result'] != dict(status='fail', draws=[y], blob=blob)
                        or run['trace'][-1]['choice_nodes'][0]['value'] != raw):
                    raise ValueError('changed raw choice')
                steps.append((stem, ref.encode(dict(program=p,seed=seed,budget=1)), ref.encode(run)))
                for op, shift, verdict in [('replay',0,'fail'), ('repair',1,'pass')]:
                    q = dict(p, fail_at=y+shift, fail_through=y+shift)
                    oracle_check(q, seed, blob, [y] if not shift else None)
                    event = dict(run['trace'][-1], verdict=verdict)
                    req = dict(op='replay', program=q, blob=blob)
                    expected = dict(trace=[event], result=dict(blob=blob))
                    steps.append((stem+'_'+op, ref.encode(req), ref.encode(expected)))
                q = dict(p, offset=1, fail_at=y+1, fail_through=y+1)
                blocked = ref.record(q, seed, budget=1)
                if (blocked['result'] != dict(status='health_check', check='filter_too_much')
                        or len(blocked['trace']) != 50 or any(e['verdict'] != 'reject' or e['draws'] != [y+1]
                        or e['choice_nodes'][0]['value'] != raw for e in blocked['trace'])):
                    raise ValueError('missed divisibility check')
                steps.append((stem+'_strict', ref.encode(dict(program=q,seed=seed,budget=1)), ref.encode(blocked)))
    digest = hashlib.sha256(json.dumps([steps], sort_keys=True).encode()).hexdigest()
    return [dict(seed=seed, budget=1)], [steps], digest


if __name__ == '__main__':
    run_campaign(campaign, 0, __doc__)
