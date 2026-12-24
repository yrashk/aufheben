"""Shrink raw float choices under changing callback windows and replay the winner."""
import contextlib
import hashlib
import io
import json

from affine_history import run_campaign
import oracle
import reference as ref


def examples(seed):
    rows = []
    def draw(tc):
        rows.append(dict(width=tc.draw(ref.g.sampled_from([32,64])),
                         exponent=tc.draw(ref.g.integers(24,35)),
                         through=tc.draw(ref.g.integers(4,7))/8,
                         budget=tc.draw(ref.g.sampled_from([1,2,3,9,11,32])),
                         seed=tc.draw(ref.g.integers(0,2**63-1)),
                         limit=tc.draw(ref.g.integers(1,12))))
    ref.h.run(draw, seed=seed, test_cases=12, phases=[ref.h.Phase.generate], database=None)
    if len(rows) != 12:
        raise ValueError('missing shrink histories')
    return rows


def probes(width, exponent, through, budget, seed, limit):
    def run(name, lo, hi, lower, upper, *, bits=width, inner=0, count=budget):
        p = dict(kind='float', width=bits, lo=lo, hi=hi, fail_at=lower, fail_through=upper)
        return name, dict(program=p, seed=inner, budget=count), ref.encode(oracle.record(p,inner,count))

    tiny = 2.0**(-149 if width == 32 else -1074)
    inclusive = run('inclusive',0.,1.,tiny,1.)
    interior = run('interior',0.,1.,tiny,through)
    negative = run('negative',-1.,0.,-1.,-tiny)
    for step, winner in [(inclusive,1.), (interior,0.5), (negative,-1.)]:
        if step[2]['result'].get('draws') != [oracle.portable(winner)]:
            raise ValueError(('wrong winner', step))
        yield step
    accepted = [e['draws'][0] for e in interior[2]['trace'] if e.get('accepted')]
    if accepted != [oracle.portable(2.**-i) for i in range(10,0,-1)]:
        raise ValueError(('missing ascending fractions', accepted))

    # The same public value can hide both an accepted and a rejected raw choice.
    edge = 2.0**exponent
    high = edge + 2.0**(exponent-23)
    for name, top in [('collision',edge), ('relax',high)]:
        step = run(name,edge,high,edge,top,bits=32,count=1)
        attempts = [e for e in step[2]['trace'] if e['phase']=='shrink']
        if ([e['choice_nodes'][0]['value'] for e in attempts] != [edge, edge+1, edge+2]
                or [e['accepted'] for e in attempts] != [True,False,False]
                or attempts[0]['draws'] != attempts[1]['draws']
                or attempts[1]['verdict'] != 'fail'):
            raise ValueError(('missing raw collision', attempts))
        yield step
    yield run('threshold',0.,16.,float(limit),16.,inner=seed)
    yield run('zeros',-0.,0.,0.,0.)

    # Replay the final tape under both predicates, preserving raw node metadata.
    _, req, original = inclusive
    blob = original['result']['blob']
    for name, check, verdict in [('replay',req,'fail'), ('repair',interior[1],'pass')]:
        p = check['program']
        with contextlib.redirect_stderr(io.StringIO()):
            try:
                recorded = ref.record(p,0,blob,generator=oracle.generator(p))
            except ref.h.DidNotReproduce:
                if verdict != 'pass':
                    raise
            else:
                if verdict != 'fail' or recorded['result'].get('draws') != [1.0]:
                    raise ValueError('changed predicate reproduced')
        event = dict(original['trace'][-1],verdict=verdict)
        yield name, dict(op='replay', program=p, blob=blob), dict(trace=[event],result=dict(blob=blob))


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1586101, __doc__)
