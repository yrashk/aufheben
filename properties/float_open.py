"""Change bound syntax while preserving the exact representable float interval."""
import argparse
import json
from pathlib import Path
import struct

import oracle
from conformance import difference
from reference import g, h


def variants(width, region, shift, span, negative):
    size, fmt, mantissa = (4, '>f', 23) if width == 32 else (8, '>d', 52)

    def real(n):
        return struct.unpack(fmt, n.to_bytes(size, 'big'))[0]

    if region == 'zero':
        # next_up(-tiny) and next_down(tiny) keep opposite zero signs.
        a, lo, hi, b = -real(1), -0., 0., real(1)
    else:
        start = {'tiny': 1, 'normal': 1 << mantissa,
                 'unit': (2**(width-mantissa-1)//2-1) << mantissa}[region]
        start += shift if region == 'tiny' else -shift
        a, lo, hi, b = map(real, (start-1, start, start+span, start+span+1))
        if negative:
            a, lo, hi, b = -b, -hi, -lo, -a
    p = dict(kind='float', width=width, lo=lo, hi=hi)
    yield 'closed', p
    yield 'lower', dict(p, lo=a, lo_open=True)
    yield 'upper', dict(p, hi=b, hi_open=True)
    yield 'both', dict(p, lo=a, hi=b, lo_open=True, hi_open=True)


def validate(runs):
    for name, trace in runs.items():
        delta = difference(runs['closed'], trace)
        if delta:
            raise ValueError((name, delta))


def generate(seed, count, *, edges=False):
    groups = {}

    def draw(tc):
        width = tc.draw(g.sampled_from([32, 64]))
        region = tc.draw(g.sampled_from(['zero', 'tiny', 'normal', 'unit']))
        shift = tc.draw(g.integers(0, 6))
        span = tc.draw(g.integers(0, 12))
        negative = tc.draw(g.booleans())
        s = tc.draw(g.integers(0, 2**64-1)) ^ seed
        budget = tc.draw(g.sampled_from([1, 2, 10, 11, 24]))
        if edges:
            # Force exactly one endpoint onto the normal/subnormal boundary
            # or step past either sign of zero to the first nonzero value.
            region = 'tiny' if region in ('zero', 'tiny') else 'normal'
            shift = 0
        runs = {}
        for name, program in variants(width, region, shift, span, negative):
            if edges and region == 'tiny':
                if negative and program.get('hi_open'):
                    program['hi'] = 0.
                if not negative and program.get('lo_open'):
                    program['lo'] = -0.
            case = dict(program=program, seed=s, budget=budget)
            runs[name] = oracle.record(program, s, budget)['trace']
            if len(runs[name]) != budget:
                raise ValueError('Short float history')
            groups.setdefault(name, []).append(dict(case=case, region=region))
        validate(runs)

    h.run(draw, seed=seed, test_cases=count, database=None, print_blob=False,
          phases=[h.Phase.generate], suppress_health_check=[h.HealthCheck.too_slow])
    return {name: dict(seed=seed, count=count, examples=rows, hegeltest=h.__version__,
                       libhegel=h._native.version()) for name, rows in groups.items()}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed', type=int, required=True)
    parser.add_argument('--count', type=int, required=True)
    parser.add_argument('--edges', action='store_true')
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    prefix = 'edge' if args.edges else 'open'
    for name, report in generate(args.seed, args.count, edges=args.edges).items():
        (args.out / f'float-{prefix}-{name}.json').write_text(json.dumps(report, indent=2)+'\n')
