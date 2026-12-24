"""Replay a list whose prefix exceeds a machine word and whose full sum is zero."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign
from list_prefix import canonical
from stacked_replay import compare_rows
import variable_markers as markers


def examples(seed):
    if not seed:
        return [dict(prefix=[2**62]*2, padding=0, minimum=1, bits=1087)]
    rows = []

    def draw(tc):
        i = len(rows)
        n = (2,3,4,5,8,11)[i]
        sign = (1 if i%2 else -1) * (-1 if seed%4==1 else 1)
        delta = tc.draw(ref.g.lists(ref.g.integers(0,511),min_size=n,max_size=n))
        prefix = [sign*(2**62+x) for x in delta]
        if n==4:
            # A low word of zero must not pass the oversized-divisor check.
            prefix[-1] -= sign*sum(delta)
        rows.append(dict(prefix=prefix, padding=tc.draw(ref.g.integers(0,255)),
                         minimum=tc.draw(ref.g.integers(1,n-1)),
                         bits=tc.draw(ref.g.sampled_from([1087,1535,2047]))))

    ref.h.run(draw,seed=seed,test_cases=6,database=None,phases=[ref.h.Phase.generate])
    if len(rows)!=6:
        raise ValueError('missing list length')
    return rows


def history(prefix,padding,minimum,bits):
    total = sum(prefix)
    full = prefix + [-v for v in reversed(prefix)]
    n = len(prefix)
    bound = max(map(abs,prefix))+padding
    if abs(total)<2**63 or bound>=2**63 or sum(full)!=0:
        raise ValueError('expected a wide prefix and cancellation')
    d = abs(total)
    huge = 2**bits+1
    blob = canonical(tuple(full))
    for step,values,divisor,point,verdict in [
        ('window',prefix,1,total,'fail'),
        ('multiple',prefix,d,total,'fail'),
        ('repair',prefix,d,total+1,'pass'),
        ('retune',prefix,d+1,total,'reject'),
        ('oversized',prefix,huge,total,'reject'),
        ('cancel',full,huge,0,'fail'),
        ('marked',full,d,0,'fail'),
        ('cut',prefix,d,total,'fail'),
    ]:
        variable = step in ('marked','cut')
        size = len(values)
        p = dict(kind='list',lo=-bound,hi=bound,minimum=minimum if variable else size,
                 maximum=size,multiple_of=divisor,fail_at=point,fail_through=point)
        source = markers.canonical(tuple(full)) if variable else blob
        req = dict(op='replay',program=p,blob=source,observe_rejection=True)
        observed = 'reject' if sum(values)%divisor else 'fail' if sum(values)==point else 'pass'
        if observed != verdict:
            raise ValueError('wrong mathematical sum')
        oracle_check(p,0,source,[values] if verdict=='fail' else None)
        if variable:
            result = markers.expected(p,values,False)
        else:
            constraints = dict(min_value=-bound,max_value=bound,weights=None,shrink_towards=0)
            nodes = [dict(type='integer',was_forced=False,value=x,constraints=constraints) for x in values]
            event = dict(phase='final',verdict=verdict,draws=[values],choice_nodes=nodes)
            result = dict(trace=[event],result=dict(blob=canonical(tuple(values))))
        yield step,req,result


def campaign(seed):
    rows = examples(seed)
    cases = [[(s,ref.encode(q),ref.encode(r)) for s,q,r in history(**row)] for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


def public(seed,subset=None):
    requests,expected = [],{}
    for row in examples(seed):
        for step,q,r in history(**row):
            if subset and step!=subset:
                continue
            event = r['trace'][0]
            verdict = event['verdict']
            n = 1 if verdict=='fail' else 4
            requests.append((step,q))
            expected[json.dumps(q,sort_keys=True)] = dict(calls=[event['draws']]*n,
                reached_assertion=[verdict!='reject']*n,status=event['draws'] if n==1 else 'miss')
    if not requests:
        raise ValueError('unknown list sum subset')
    return compare_rows('list-total-public',seed,requests,lambda q:expected[json.dumps(q,sort_keys=True)])


if __name__ == '__main__':
    run_campaign(campaign,1525101,__doc__)
