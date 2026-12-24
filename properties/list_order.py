"""Replay equal totals in different orders, force an interior stop and recover from a short tape."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign
from list_prefix import canonical
from list_total import examples
from stacked_replay import compare_rows
import variable_markers as markers


def history(prefix, padding, minimum, bits):
    grouped = prefix + [-x for x in reversed(prefix)]
    paired = [v for x in prefix for v in (x, -x)]
    bound = max(map(abs, prefix)) + padding
    n = len(prefix)
    divisor = 2**bits + 1
    if not (sum(grouped) == sum(paired) == sum(paired[:2]) == 0
            and 2**63 <= abs(sum(grouped[:2])) < divisor):
        raise ValueError('need equal totals and divergent cuts')
    parts = markers.records(grouped)
    parts[2*n] = markers.FALSE
    stopped = markers.envelope(markers.tape(parts), False)
    for step, tape, size, point, verdict in [
        ('grouped', grouped, 2*n, 0, 'fail'),
        ('paired', paired, 2*n, 0, 'fail'),
        ('wide', grouped, 2, 0, 'reject'),
        ('zero', paired, 2, 0, 'fail'),
        ('repair', paired, 2, 1, 'pass'),
        ('stop', grouped, n, 0, 'reject'),
        ('force', grouped, 2*n, 0, 'fail'),
        ('recover', grouped, 2*n, 0, 'fail'),
    ]:
        xs = tape[:size]
        p = dict(kind='list', lo=-bound, hi=bound, multiple_of=divisor,
                 minimum=size, maximum=size, fail_at=point, fail_through=point)
        if (sum(xs)%divisor != 0) != (verdict=='reject') or (sum(xs)==point) != (verdict=='fail'):
            raise ValueError(step)
        if step in ('stop','force'):
            p.update(minimum=minimum if step=='stop' else n+1, maximum=2*n)
            source = stopped
            result = markers.expected(p,xs,False)
            result['trace'][0]['verdict'] = verdict
        else:
            source = canonical(tuple(tape))
            limits = dict(min_value=-bound,max_value=bound,weights=None,shrink_towards=0)
            nodes = [dict(type='integer',value=x,constraints=limits,was_forced=False) for x in xs]
            event = dict(phase='final',verdict=verdict,draws=[xs],choice_nodes=nodes)
            result = dict(trace=[event],result=dict(blob=canonical(tuple(xs))))
        q = dict(op='replay',program=p,blob=source,observe_rejection=True)
        oracle_check(p,0,source,[xs] if verdict=='fail' else None)
        if step=='recover':
            short = dict(q,blob=canonical(tuple(prefix)))
            oracle_check(p,0,short['blob'],None)
            result = dict(control=(q,result),retry=True)
            q = short
        yield step,q,result


def campaign(seed):
    rows = examples(seed)
    cases = [[(s,ref.encode(q),ref.encode(r)) for s,q,r in history(**row)] for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


def public(seed,subset=None):
    requests,expected = [],{}
    for row in examples(seed):
        for step,q,r in history(**row):
            if step=='recover' or (subset and step!=subset):
                continue
            event = r['trace'][0]
            verdict = event['verdict']
            n = 1 if verdict=='fail' else 4
            requests.append((step,q))
            expected[json.dumps(q,sort_keys=True)] = dict(calls=[event['draws']]*n,
                reached_assertion=[verdict!='reject']*n,status=event['draws'] if n==1 else 'miss')
    if not requests:
        raise ValueError('unknown public order subset')
    return compare_rows('list-order-public',seed,requests,lambda q:expected[json.dumps(q,sort_keys=True)])


if __name__=='__main__':
    run_campaign(campaign,1527101,__doc__)
