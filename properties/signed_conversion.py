"""An identity map must keep the verdict at the signed 32-bit minimum."""
import hashlib
import json

from affine_history import ref, run_campaign
from conformance import difference
from counted_replay import oracle_check
from mixed_campaign import payload
from pair_replay import body


def campaign(seed):
    x = -2**31
    rows = [dict(seed=seed, raw=x)]
    history = []
    for step, p, budget in [
            ('generate', dict(kind='integer', lo=x, hi=x, fail_at=x, fail_through=x), 1),
            ('shrink', dict(kind='integer', lo=x-1, hi=x+1, fail_at=x-1, fail_through=x), 3)]:
        base = ref.record(p, seed, budget=budget)
        blob = base['result']['blob']
        if payload(blob) != body([x]) or not any(
                e['phase'] == step and e['draws'] == [x] and e['verdict'] == 'fail'
                for e in base['trace']):
            raise ValueError('missing signed endpoint')
        for suffix, q in [('', p), ('_identity', dict(p, kind='affine', scale=1, offset=0))]:
            run = ref.record(q, seed, budget=budget)
            if difference(base['trace'], run['trace']) or difference(base['result'], run['result']):
                raise ValueError('identity changed observations')
            history.append((step+suffix, dict(program=q, seed=seed, budget=budget), run))
        for suffix, verdict, target in [('replay', 'fail', x), ('repair', 'pass', x+1)]:
            q = dict(p, fail_at=target, fail_through=target)
            oracle_check(q, seed, blob, [x] if verdict == 'fail' else None)
            event = dict(base['trace'][-1], verdict=verdict)
            history.append((step+'_'+suffix, dict(op='replay', program=q, blob=blob),
                            dict(trace=[event], result=dict(blob=blob))))
    # A rejected shrink keeps accepted=false, isolating the verdict field.
    p = dict(kind='integer', lo=x-5, hi=x+1, multiple_of=7, fail_at=x-5,
             fail_through=x, suppress_filter=True)
    rejected = ref.record(p, 8, budget=3)
    if not any(e['phase'] == 'shrink' and e['draws'] == [x] and
               e['verdict'] == 'reject' and not e['accepted'] for e in rejected['trace']):
        raise ValueError('missing rejected shrink')
    history.append(('reject', dict(program=p, seed=8, budget=3), rejected))
    # Preserve the verdict category even when the probe cannot replace
    # the current best. With a single valid case the simple draw is off.
    for name, inner, q, verdict in [
            ('idle', 1, dict(kind='integer', lo=x, hi=x+2, fail_at=x, fail_through=x+1), 'fail'),
            ('residue', 2, dict(kind='integer', lo=x-5, hi=x, multiple_of=7, fail_at=x-5), 'reject')]:
        run = ref.record(q, inner, budget=1)
        first = next(e for e in run['trace'] if e['draws'] == [x])
        if first['phase'] != 'shrink' or first['verdict'] != verdict or first['accepted']:
            raise ValueError('wrong first visit to the minimum')
        history.append((name, dict(program=q, seed=inner, budget=1), run))
    return rows, [history], hashlib.sha256(json.dumps([history], sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 6, __doc__)
