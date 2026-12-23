"""Translate narrow distribution windows between opposite signed 128-bit tails."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign
from dependent_history import validate
from list_prefix import canonical


def examples(seed):
    rows = []

    def draw(tc):
        bits = tc.draw(ref.g.sampled_from([88, 96, 112, 127]))
        span = tc.draw(ref.g.sampled_from([255, 256, 257, 2**64, 2**(bits-48)]))
        budget = tc.draw(ref.g.sampled_from([1, 2, 10, 11, 17]))
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        tc.assume(all((bits, span) != (r['bits'], r['span']) for r in rows))
        rows.append(dict(bits=bits, span=span, budget=budget, seed=inner))

    ref.h.run(draw, seed=seed, test_cases=12, database=None, phases=[ref.h.Phase.generate])
    if len(rows) != 12:
        raise ValueError('incomplete tail campaign')
    return rows


def positions(trace, budget, lo):
    # The first simplest value points in opposite directions. Restrict
    # translation to fresh random callbacks before the first copy attempt.
    return [[x-lo for x in e['draws']] for e in trace[int(budget>1):10]]


def probes(bits, span, seed, budget):
    previous = None
    for name, lo in [('positive', 2**bits-1-span), ('negative', -2**bits)]:
        p = dict(kind='dependent', lo=lo, hi=lo+span)
        result = ref.record(p, seed, budget=budget)
        validate(p, result, budget)
        trace = result['trace']
        offsets = positions(trace, budget, lo)
        if not offsets or (previous is not None and offsets != previous):
            raise ValueError('translated positions changed')
        previous = offsets
        yield name, dict(program=p, seed=seed, budget=budget), result
        source = trace[int(budget>1)]
        xs = source['draws']
        saved = canonical(tuple(xs))
        # Change the lower threshold unless the final draw is already
        # INT128_MAX. In that case move the upper threshold down instead.
        for suffix, fixed in [('replay', False), ('repair', True)]:
            q = dict(p, fail_at=xs[-1])
            if fixed:
                if xs[-1] == 2**127-1:
                    q['fail_through'] = xs[-1]-1
                else:
                    q['fail_at'] += 1
            oracle_check(q, seed, saved, None if fixed else xs)
            event = dict(source, phase='final', verdict='pass' if fixed else 'fail')
            yield name+'_'+suffix, dict(op='replay', program=q, blob=saved), dict(trace=[event], result=dict(blob=saved))


def campaign(seed):
    rows = examples(seed)
    cases = [[(name, ref.encode(req), ref.encode(result)) for name, req, result in probes(**row)]
             for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1480301, __doc__)
