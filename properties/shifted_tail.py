"""Separate collapsed distribution windows from nearby inverse-CDF samples."""
import hashlib
import json

from affine_history import ref, run_campaign


def campaign(seed):
    rows = []

    def generate(tc):
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        budget = tc.draw(ref.g.integers(1, 10))
        offset = tc.draw(ref.g.integers(0, 1023))
        row = dict(seed=inner, budget=budget, offset=offset)
        tc.assume(row not in rows)
        rows.append(row)

    ref.h.run(generate, seed=seed, test_cases=12, database=None, phases=[ref.h.Phase.generate])
    histories = []
    for row in rows:
        steps = []
        for name, width in [('short', 1023), ('long', 65535)]:
            lo = 2**47-row['offset']
            for sign, a, b in [('positive', lo, lo+width), ('negative', -lo-width, -lo)]:
                p = dict(kind='integer', lo=a, hi=b)
                q = dict(program=p, seed=row['seed'], budget=row['budget'])
                result = ref.record(p, q['seed'], budget=q['budget'])
                if len(result['trace']) != q['budget'] or any(
                        not a <= e['draws'][0] <= b or e['choice_nodes'][0]['value'] != e['draws'][0]
                        for e in result['trace']):
                    raise ValueError('wrong interval')
                steps.append((sign+'_'+name, q, result))
        histories.append(steps)
    return rows, histories, hashlib.sha256(json.dumps(histories, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1501471, __doc__)
