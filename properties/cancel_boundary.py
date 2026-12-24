"""Separate coefficient width, intermediate width and final image width."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign


def campaign(seed):
    if seed != 0:
        raise ValueError('fixed boundary requires seed zero')
    steps = []
    divisor = 2**127 - 1
    unit = 10**511 // (2*divisor) * (2*divisor) + 2*divisor
    for sign, label in [(-1, 'negative'), (1, 'positive')]:
        x = sign*3
        blob = None
        for name, scale, offset in [
            ('small', 1, -x),
            ('divisor', 1, -x),
            ('cancel', unit, -x*unit),
            ('carry', 4*unit, -sign*9*unit),
            ('image', 4*unit, 0),
            ('limb', unit * (2**191 - 1), 0),
            ('scale', 10*unit, 0),
            ('offset', 4*unit, -x*4*unit),
        ]:
            y = scale*x + offset
            modulus = {"small": 3, "limb": 2**191 - 1}.get(name, divisor)
            p = dict(kind='affine', lo=x, hi=x, scale=scale, offset=offset,
                     even_only=True, multiple_of=modulus, fail_at=y, fail_through=y)
            run = ref.record(p, seed, budget=1)
            if blob is None:
                blob = run['result']['blob']
            if run['result'] != dict(status='fail', draws=[y], blob=blob):
                raise ValueError('projection changed the tape')
            if [e['phase'] for e in run['trace']] != ['generate']+['unreported']*5+['final']:
                raise ValueError('unexpected singleton shrink')
            for event in run['trace']:
                if event['draws'] != [y] or event['verdict'] != 'fail':
                    raise ValueError('wrong projected failure')
                if event['choice_nodes'] and event['choice_nodes'][0]['value'] != x:
                    raise ValueError('lost source choice')
            stem = label+'_'+name
            steps.append((stem, ref.encode(dict(program=p, budget=1, seed=seed)), ref.encode(run)))
            for op, delta, verdict in [('replay',0,'fail'), ('repair',1,'pass')]:
                q = dict(p, fail_at=y+delta, fail_through=y+delta)
                oracle_check(q, seed, blob, [y] if not delta else None)
                expected = dict(trace=[dict(run['trace'][-1], verdict=verdict)], result=dict(blob=blob))
                req = dict(op='replay', program=q, blob=blob)
                steps.append((stem+'_'+op, ref.encode(req), ref.encode(expected)))
    digest = hashlib.sha256(json.dumps([steps], sort_keys=True).encode()).hexdigest()
    return [dict(seed=seed, budget=1)], [steps], digest


if __name__ == '__main__':
    run_campaign(campaign, 0, __doc__)
