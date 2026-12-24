"""Hold list choices fixed while changing filter suppression and divisibility."""
import hashlib
import json

from affine_history import ref, run_campaign
from list_schedule import validate


def examples(seed):
    rows = []

    def draw(tc):
        low = tc.draw(ref.g.integers(1, 4))
        high = low + tc.draw(ref.g.integers(0, 3))
        bound = tc.draw(ref.g.sampled_from([2, 7, 128, 257]))
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        budget = tc.draw(ref.g.sampled_from([1, 2, 10, 11, 17]))
        tc.assume(all((low, high, bound) != (r['minimum'], r['maximum'], r['hi']) for r in rows))
        rows.append(dict(minimum=low, maximum=high, hi=bound, seed=inner, budget=budget))

    ref.h.run(draw, seed=seed, test_cases=6, database=None, phases=[ref.h.Phase.generate])
    if len(rows) != 6:
        raise ValueError('incomplete list exhaustion campaign')
    return rows


def probes(minimum, maximum, hi, seed, budget, *, lo=1, release=1):
    base = dict(kind='list', minimum=minimum, maximum=maximum, lo=lo, hi=hi)
    impossible = maximum*max(abs(lo),abs(hi)) + 1
    prefix = None
    for name, divisor, suppress, count, status in [
        ('health', impossible, False, 50, dict(status='health_check', check='filter_too_much')),
        ('exhaust', impossible, True, 459, dict(status='unsatisfiable')),
        ('release', release, False, budget, dict(status='pass')),
    ]:
        p = dict(base, multiple_of=divisor, suppress_filter=suppress)
        result = ref.record(p, seed, budget=budget)
        trace = result['trace']
        if result['result'] != status or len(trace) != count:
            raise ValueError('unexpected filter termination')
        validate(p, trace, budget, expected_valid=budget if name == 'release' else 0)
        if prefix is None:
            prefix = trace
        elif suppress and trace[:50] != prefix:
            raise ValueError('suppression changed the rejected prefix')
        elif name == 'release':
            for old, new in zip(prefix, trace[:10]):
                if old['choice_nodes'] != new['choice_nodes']:
                    raise ValueError('predicate changed pre-mutation choices')
        yield name, dict(program=p, seed=seed, budget=budget), result


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1478001, __doc__)
