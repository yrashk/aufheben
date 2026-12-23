"""Send exact binary64 endpoints through each worker's JSON number reader."""
import json
from pathlib import Path
import struct
import sys


def cases(seed=1452095):
    # Small decimal significands expose rounding errors near underflow.
    # Walk both sides of the boundary where the exponent field becomes one.
    for magnitude in [*range(1, 129), *range(2**52 - 32, 2**52 + 32)]:
        for sign in (0, 1):
            bits = magnitude | (sign << 63)
            x, = struct.unpack('>d', bits.to_bytes(8, 'big'))
            # Singleton bounds expose a parse error on the very first draw,
            # regardless of which sampling strategy the stream selects.
            yield dict(program=dict(kind='float', width=64, lo=x, hi=x),
                       seed=seed + magnitude * 2 + sign, budget=1)


if __name__ == '__main__':
    from reference import h
    report = dict(hegeltest=h.__version__, libhegel=h._native.version(),
                  examples=[dict(case=case) for case in cases()])
    Path(sys.argv[1]).write_text(json.dumps(report, indent=2, allow_nan=False) + '\n')
