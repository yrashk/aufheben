"""Cancel a wide affine product at the reduced raw choice, then move the predicate."""
import hashlib
import json

from affine_history import ref, run_campaign
from joint_filter import probes, programs


def campaign(seed):
    rows = programs(seed, shifted=True)
    cases = []
    for i, row in enumerate(rows):
        p = row['program']
        base = ref.record(p, row['seed'], budget=row['budget'])
        pivot, = base['result']['draws']
        d = p['multiple_of']
        bits = (129, 191, 256, 511)[i % 4]
        factor = 2**bits//d*d+1
        row['scale'] = factor if row['scale'] > 0 else -factor
        target = (i//4-1)*d
        row['offset'] = target-row['scale']*pivot
        steps = []
        for name, q, result in probes(**row):
            if name not in ('mapped_short', 'mapped', 'replay', 'repair'):
                continue
            if name == 'mapped':
                if result['result']['draws'] != [target]:
                    raise ValueError('missed cancellation')
                for phase in ('generate', 'shrink'):
                    if not any(e['phase']==phase and e['verdict']=='reject' and
                               abs(e['draws'][0]) >= 2**127 for e in result['trace']):
                        raise ValueError(('missing wide rejection', phase))
                raw = result['trace'][-1]['choice_nodes'][0]['value']
                program = q['program']
                if abs(program['scale']*raw) < 2**127 or abs(program['offset']) < 2**127:
                    raise ValueError('small operands')
            steps.append((name, ref.encode(q), ref.encode(result)))
        cases.append(steps)
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1503601, __doc__)
