"""Probe signed CDF endpoints at each exponent before uniform sampling takes over."""
import hashlib
import json

from affine_history import ref, run_campaign


def campaign(seed):
    rows = []

    def generate(tc):
        index = len(rows)
        bits = 32 + index % 21
        width = tc.draw(ref.g.sampled_from([4095, 65535, 98303]))
        offset = tc.draw(ref.g.integers(1, width-1))
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        budget = tc.draw(ref.g.integers(2, 16))
        row = dict(bits=bits, width=width, offset=offset, seed=inner, budget=budget)
        tc.assume(row not in rows)
        rows.append(row)

    ref.h.run(generate, seed=seed, test_cases=126, database=None, phases=[ref.h.Phase.generate])
    cases = []
    for row in rows:
        lo = 2**row['bits']-row['offset']
        hi = lo+row['width']
        history = []
        for name, a, b in [('positive', lo, hi), ('negative', -hi, -lo)]:
            p = dict(kind='integer', lo=a, hi=b)
            q = dict(program=p, seed=row['seed'], budget=row['budget'])
            run = ref.record(p, q['seed'], budget=q['budget'])
            if len(run['trace']) != q['budget'] or run['trace'][0]['draws'] != [a if a > 0 else b]:
                raise ValueError('missing initial simple choice')
            history.append((name, q, run))
        cases.append(history)
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1501777, __doc__)
