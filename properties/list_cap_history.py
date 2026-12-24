"""At capacity a shrink prefix interrupts where explicit replay supplies a forced stop."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign
from oracle import validate_sequence, validate_sum_history
from variable_markers import expected, records, tape
from wide_replay import envelope


def draw_run(hi, maximum, minimum, seed, budget, limit):
    p = dict(kind='list', lo=0, hi=hi, minimum=minimum, maximum=maximum, fail_at=limit)
    run = ref.record(p, seed, budget=budget)
    partial = next((e for e in run['trace'] if e['verdict'] == 'interrupted'
                    and len(e['choice_nodes']) == 2*maximum), None)
    return p, run, partial


def examples(seed):
    rows = [dict(hi=3, maximum=2, minimum=0, seed=6018027440425668119, budget=8, limit=3)]

    def draw(tc):
        hi = tc.draw(ref.g.integers(2, 12))
        maximum = tc.draw(ref.g.integers(2, 4))
        row = dict(hi=hi, maximum=maximum, minimum=tc.draw(ref.g.integers(0, maximum-1)),
                   seed=tc.draw(ref.g.integers(0, 2**32-1)), budget=tc.draw(ref.g.integers(4, 20)),
                   limit=tc.draw(ref.g.integers(1, hi*maximum)))
        tc.assume(row not in rows)
        _, _, partial = draw_run(**row)
        tc.assume(partial is not None)
        rows.append(row)

    ref.h.run(draw, seed=seed, test_cases=7, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 8:
        raise ValueError('missing cap interruptions')
    return rows


def probes(**row):
    p, run, partial = draw_run(**row)
    validate_sequence(p, run)
    validate_sum_history(p, run)
    if partial is None:
        raise ValueError('no interrupted cap')
    yield 'interrupt', dict(program=p, seed=row['seed'], budget=row['budget']), run
    xs = [node['value'] for node in partial['choice_nodes'][1::2]]
    for name, delta in [('complete', 0), ('repair', 1)]:
        q = dict(p, fail_at=sum(xs)+delta)
        blob = envelope(tape(records(xs)[:-1]), False)
        oracle_check(q, row['seed'], blob, None if delta else [xs])
        result = expected(q, xs, bool(delta))
        if result['trace'][0]['choice_nodes'][:-1] != partial['choice_nodes']:
            raise ValueError('cap replay altered the consumed prefix')
        yield name, dict(op='replay', program=q, blob=blob), result


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1485211, __doc__)
