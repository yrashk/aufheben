"""Remove a signed sum filter, then restore it on the nearer recording."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign
from mixed_campaign import payload
from pair_filter_history import body, order
from signed_pair_history import examples, probes as signed_probes


def probes(**row):
    parent = {step: (req, run) for step, req, run in signed_probes(**row)}
    wide, filtered = parent['wide']
    p = dict(wide['program'])
    d = p.pop('multiple_of')
    t = parent['raw'][0]['program']['fail_at']
    req = dict(wide, program=p, budget=row['budget'])
    run = ref.record(p, req['seed'], budget=req['budget'])
    nearest = t + (d-1 if t < 0 else 1-d)
    right = max(p['lo'], min(p['hi'], nearest))
    target = [nearest-right, right]
    blob = run['result']['blob']
    original, = filtered['result']['draws']
    if (nearest % d == 0 or order(target) >= order(original) or
            run['result']['draws'] != [target] or payload(blob) != body(target)):
        raise ValueError('missing nearer nonmultiple')
    for e in run['trace']:
        if e['verdict'] == 'interrupted':
            continue
        total = sum(e['draws'][0])
        expected = 'fail' if abs(total-t) < d else 'pass'
        if e['verdict'] != expected:
            raise ValueError('wrong relaxed verdict')
    yield 'relax', req, run
    for name, q, verdict in [('replay', p, 'fail'), ('refilter', wide['program'], 'reject'),
                             ('repair', parent['raw'][0]['program'], 'pass')]:
        oracle_check(q, req['seed'], blob, [target] if verdict == 'fail' else None)
        event = dict(run['trace'][-1], verdict=verdict)
        packet = dict(op='replay', program=q, blob=blob)
        if verdict == 'reject':
            packet['observe_rejection'] = True
        yield name, packet, dict(trace=[event], result=dict(blob=blob))


def campaign(seed):
    rows = examples(seed)
    histories = [list(probes(**row)) for row in rows]
    return rows, histories, hashlib.sha256(json.dumps(histories, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1490001, __doc__)
