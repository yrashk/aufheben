"""One raw choice, three projections on either side of the signed wire tag."""
import hashlib
import json

from affine_history import ref, run_campaign, oracle_check


def campaign(seed):
    if seed != 0:
        raise ValueError('fixed regression requires seed zero')
    steps = []
    for sign, label in [(-1, 'negative'), (1, 'positive')]:
        x = sign*2**62
        blob = None
        for delta, side in [(-1, 'inside'), (0, 'edge'), (1, 'outside')]:
            y = 2*x+sign*delta
            p = dict(kind='affine', lo=x, hi=x, scale=2, offset=sign*delta, fail_at=y)
            run = ref.record(p, seed, budget=1)
            if blob is None:
                blob = run['result']['blob']
            if run['result'] != dict(status='fail', draws=[y], blob=blob):
                raise ValueError('projection changed the tape')
            if [e['phase'] for e in run['trace']] != ['generate']+['unreported']*5+['final']:
                raise ValueError('unexpected singleton shrink')
            final = run['trace'][-1]
            if final['choice_nodes'][0]['value'] != x:
                raise ValueError('wrong raw choice')
            stem = label+'_'+side
            steps.append((stem, ref.encode(dict(program=p, budget=1, seed=seed)), ref.encode(run)))
            for op, threshold, verdict in [('replay',y,'fail'), ('repair',y+1,'pass')]:
                q = dict(p, fail_at=threshold)
                oracle_check(q, seed, blob, [y] if verdict=='fail' else None)
                expected = dict(trace=[dict(final, verdict=verdict)], result=dict(blob=blob))
                req = dict(op='replay', program=q, blob=blob)
                steps.append((stem+'_'+op, ref.encode(req), ref.encode(expected)))
    digest = hashlib.sha256(json.dumps([steps], sort_keys=True).encode()).hexdigest()
    return [dict(seed=seed, budget=1)], [steps], digest


if __name__ == '__main__':
    run_campaign(campaign, 0, __doc__)
