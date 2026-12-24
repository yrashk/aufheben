"""Cross the signed encoding boundary while preserving both assumptions."""
import hashlib
import json

from affine_history import ref, run_campaign
from joint_filter import probes, programs


def campaign(seed):
    rows = programs(seed, shifted=True)
    cases = []
    for i, row in enumerate(rows):
        # Keep the resulting affine coefficients signed 64 bit. Make the
        # projected failure wider than a word by scaling the existing output.
        p = row['program']
        d = p['multiple_of']
        bound = (2**63-1-abs(row['offset'])) // abs(p['offset'])
        factor = (bound-1)//d*d+1
        row['scale'] = factor if i%2 else -factor
        steps = []
        for name, q, result in probes(**row):
            if name not in ('mapped_short', 'mapped', 'replay', 'repair'):
                continue
            if name == 'mapped':
                if abs(result['result']['draws'][0]) < 2**63:
                    raise ValueError('missing tagged failure')
                if not any(e['verdict']=='reject' and abs(e['draws'][0]) >= 2**63
                           for e in result['trace'] if e['phase']=='shrink'):
                    raise ValueError('missing wide rejection')
            steps.append((name, ref.encode(q), ref.encode(result)))
        cases.append(steps)
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1503103, __doc__)
