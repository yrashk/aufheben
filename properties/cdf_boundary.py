"""One-case regression bracketing the signed cutoff at −2**44."""
import hashlib
import json

from affine_history import run_campaign
from cdf_window import window


def boundary(seed):
    if seed != 0:
        raise ValueError('fixed regression requires seed zero')
    steps = []
    for size, label in [(516, 'below'), (517, 'last_uniform'), (518, 'first_inverse')]:
        run, offsets = window(2**44, -1, size, seed, 1)
        far, translated = window(2**61, -1, size, seed, 1)
        if (offsets == translated) != (size < 518):
            raise ValueError(('wrong cutoff', size, offsets, translated))
        steps.extend([(label, *run), (label+'_control', *far)])
    digest = hashlib.sha256(json.dumps([steps], sort_keys=True).encode()).hexdigest()
    return [dict(seed=seed, budget=1, hi=-2**44)], [steps], digest


if __name__ == '__main__':
    run_campaign(boundary, 0, __doc__)
