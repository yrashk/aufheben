"""Test signed endpoints, cache capacity and one-slot reductions."""
import hashlib
import json

from affine_history import ref, run_campaign
from counted_replay import oracle_check
from mixed_campaign import payload
from pair_replay import body


def campaign(seed):
    rows = [dict(seed=seed)]
    history = []
    for label, lo, hi, target in [
            ('below', -32769, -32769, -32769),
            ('above', 65536, 65536, 65536),
            ('minimum', -2**63, -2**63+256, -2**63),
            ('maximum', 2**63-257, 2**63-1, 2**63-1),
            ('rank', 2**62-77, 2**62+178, 2**62+1),
            ('affine', -10**17, -10**17, -10**17),
            ('capacity', -2**62-98303, -2**62, -2**62)]:
        p = dict(kind='integer', lo=lo, hi=hi, fail_at=target,
                 fail_through=target if target == lo else hi)
        if label == 'affine':
            p.update(kind='affine', scale=1, offset=0)
        q = dict(program=p, seed=seed, budget=1 if lo == hi else 20)
        result = ref.record(p, seed, budget=q['budget'])
        blob = result['result']['blob']
        if result['result']['draws'] != [target] or payload(blob) != body([target]):
            raise ValueError('wrong signed recording')
        history.append((label, ref.encode(q), ref.encode(result)))
        for suffix, delta in [('replay', 0), ('repair', 1)]:
            value = target + delta
            changed = dict(p, fail_at=value, fail_through=value)
            oracle_check(changed, seed, blob, None if delta else [target])
            event = dict(result['trace'][-1], verdict='pass' if delta else 'fail')
            req = dict(op='replay', program=changed, blob=blob)
            expected = dict(trace=[event], result=dict(blob=blob))
            history.append((label+'_'+suffix, ref.encode(req), ref.encode(expected)))
    return rows, [history], hashlib.sha256(json.dumps([history], sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 0, __doc__)
