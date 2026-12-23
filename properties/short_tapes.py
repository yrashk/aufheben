"""Check raw/zlib selection for a single signed integer, including equal lengths."""
import json
from pathlib import Path
import sys


def values():
    # Force a signed-width transition on either side of every sign bit.
    edges = {0, -(1 << 63), (1 << 63) - 1}
    for width in range(1, 9):
        bit = 1 << (8 * width - 1)
        for value in (bit - 1, bit, -bit, -bit - 1):
            if -(1 << 63) <= value < 1 << 63:
                edges.add(value)
        # Overlap the ten-byte V1 header as well as the integer itself.
        for byte in (0, 1, 8, 10, 63, 128, 254, 255):
            for pattern in (bytes([byte]), bytes([0, byte]), bytes([byte, 0, 0, 0]),
                            bytes([10, width, 0, 0, 0, byte])):
                edges.add(int.from_bytes((pattern * width)[:width], 'little', signed=True))
    return sorted(edges)


def cases():
    for x in values():
        # A singleton isolates the writer from random sampling and minimization.
        yield dict(program=dict(kind='integer', lo=x, hi=x, fail_at=x), seed=1, budget=1)


if __name__ == '__main__':
    from reference import h
    report = dict(hegeltest=h.__version__, libhegel=h._native.version(),
                  examples=[dict(case=case) for case in cases()])
    Path(sys.argv[1]).write_text(json.dumps(report, indent=2, allow_nan=False) + '\n')
