"""Separate refusal by interval width from refusal by coefficient width."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign


def campaign(seed):
    if seed != 70:
        raise ValueError('fixed first-choice regression')
    history = []
    for name, origin, width in [
        ('direct', 0, 98303), ('expanded', 0, 98304),
        ('centered', 2**20-1, 98304), ('tail', 2**20, 98304),
        ('tail_direct', 2**20, 98303),
        ('widest', 0, 2**37), ('beyond', 0, 2**37+1)
    ]:
        program = dict(kind='integer', lo=origin, hi=origin+width)
        result = ref.record(program, seed, budget=1)
        event, = result['trace']
        if event['draws'] != [origin] or event['verdict'] != 'pass':
            raise ValueError('not the closest endpoint', name)
        history.append((name, ref.encode(dict(program=program,seed=seed,budget=1)),ref.encode(result)))
    for sign, raw in [('positive',2**63-1), ('negative',-2**63)]:
        for width in (512,513):
            scale = 10**width-1
            image = (raw-1)*scale
            program = dict(kind='affine', lo=raw, hi=raw, scale=scale, offset=-scale,
                           multiple_of=9, fail_at=image, fail_through=image)
            result = ref.record(program, seed, budget=1)
            if result['result']['draws'] != [image] or any(
                    e['draws'] != [image] or e['verdict'] != 'fail' for e in result['trace']):
                raise ValueError('bad signed product', raw, width)
            name = f'{sign}_{width}'
            history.append((name, ref.encode(dict(program=program,seed=seed,budget=1)),ref.encode(result)))
            blob = result['result']['blob']
            for suffix, q, verdict in [('_replay',program,'fail'),
                                       ('_repair',dict(program,fail_at=image+1,fail_through=image+1),'pass')]:
                oracle_check(q, seed, blob, [image] if verdict == "fail" else None)
                event = dict(result['trace'][-1],verdict=verdict)
                expected = dict(trace=[event],result=dict(blob=blob))
                history.append((name+suffix, ref.encode(dict(op='replay',program=q,blob=blob)),ref.encode(expected)))
    return [dict(seed=seed)], [history], hashlib.sha256(json.dumps([history],sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 70, __doc__)
