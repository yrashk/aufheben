"""Distinguish the two filter omissions, health checks and exhaustion."""
import hashlib
import json

from affine_history import ref, run_campaign


def campaign(seed):
    if seed != 0:
        raise ValueError('fixed regression requires seed zero')
    steps = []
    for x, name in [(2, 'even'), (3, 'divisible'), (6, 'both')]:
        for suppress in (False, True):
            p = dict(kind='integer', lo=x, hi=x, even_only=True, multiple_of=3,
                     suppress_filter=suppress)
            run = ref.record(p, seed, budget=1)
            result, count = (dict(status='pass'), 1) if x == 6 else (
                (dict(status='unsatisfiable'), 459) if suppress else
                (dict(status='health_check', check='filter_too_much'), 50))
            if run['result'] != result or len(run['trace']) != count or any(
                    e['phase'] != 'generate' or e['draws'] != [x] or
                    e['verdict'] != ('pass' if x == 6 else 'reject') for e in run['trace']):
                raise ValueError((p, run['result'], len(run['trace'])))
            label = name + ('_suppressed' if suppress else '')
            steps.append((label, dict(program=p, seed=seed, budget=1), run))
    digest = hashlib.sha256(json.dumps([steps], sort_keys=True).encode()).hexdigest()
    return [dict(seed=seed, budget=1)], [steps], digest


if __name__ == '__main__':
    run_campaign(campaign, 0, __doc__)
