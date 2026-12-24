"""Live exact trace, recording and coefficient boundary checks."""
import argparse
from copy import deepcopy

from flag_errors import measure as refusals

from affine_history import measure
from projection_edges import campaign
from projection_generation import campaign as release
from projection_minimum import campaign as minimum


def verify(command):
    for generate, seeds in [(minimum, [0]), (campaign, [1500011, 1500187]),
                            (release, [1500011, 1500187])]:
        for seed in seeds:
            rows, histories, _ = generate(seed)
            actual = measure(command, histories)
            exact = {step: dict(counts={'exact': len(rows)}) for step, *_ in histories[0]}
            if actual != exact:
                raise ValueError((generate.__module__, seed, actual))

    # C and COBOL advertise a 512-digit cap. Require explicit refusal,
    # never truncation, after a successful replay of the adjacent limit.
    _, minimal, _ = minimum(0)
    controls = []
    for name, q, expected in minimal[0]:
        if name not in ('positive', 'negative'):
            continue
        edits = []
        for field in ('scale', 'offset'):
            edited = deepcopy(q)
            edited['program']['parts'][0][field][1] += '0'
            edits.append((field, edited))
        controls.append((q, expected, edits))
    scores = refusals(command, controls)
    if scores != {field: dict(counts={'refused': 2}) for field in ('scale', 'offset')}:
        raise ValueError(scores)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', required=True)
    verify(parser.parse_args().worker)
