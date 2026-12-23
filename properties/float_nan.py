"""Keep every NaN from a fixed seed range and compare both public widths."""
import json
from pathlib import Path
import sys

import oracle
from reference import h


def generate(stop=2048):
    rows = []
    for seed in range(stop):
        p = dict(kind='float', width=64)
        event, = oracle.record(p, seed, 1)['trace']
        word = int(event['draws'][0][1], 16)
        if (word & 0x7fffffffffffffff) <= 0x7ff0000000000000:
            continue
        for width in (64, 32):
            program = dict(p, width=width)
            actual, = oracle.record(program, seed, 1)['trace']
            node, = actual['choice_nodes']
            if actual['draws'] != event['draws'] or node['value'] != ['float', word]:
                raise ValueError(('NaN payload changed', seed, width, actual))
            rows.append(dict(case=dict(program=program, seed=seed, budget=1),
                             bits=f'{word:016x}'))
    return dict(hegeltest=h.__version__, libhegel=h._native.version(),
                stop=stop, examples=rows)


if __name__ == '__main__':
    Path(sys.argv[1]).write_text(json.dumps(generate(), indent=2)+'\n')
