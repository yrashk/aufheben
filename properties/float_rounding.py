"""Replay binary64 neighbors around binary32 ties, normal transitions and overflow."""
import math
import struct

from float_bounds import pattern_probes, verify


def patterns():
    # The first and second midpoints alternate which significand is even.
    # Stay at or above the smallest legal nonzero binary32 magnitude.
    for word in (1, 2, 0x007ffffe, 0x007fffff, 0x00800000, 0x3f7fffff,
                 0x3f800000, 0x3f800001, 0x4b800000, 0x7f7ffffe, 0x7f7fffff):
        lo, = struct.unpack(">f", word.to_bytes(4, "big"))
        # The next power of two defines the overflow threshold.
        hi = 2.**128 if word == 0x7f7fffff else struct.unpack(">f", (word+1).to_bytes(4, "big"))[0]
        tie = (lo + hi) / 2
        for x in (math.nextafter(tie, lo), tie, math.nextafter(tie, hi)):
            for y in (x, -x):
                yield int.from_bytes(struct.pack(">d", y), "big")


def probes():
    return pattern_probes(32, patterns())


if __name__ == "__main__":
    from boundary_campaign import run
    run(__doc__, probes, verify, "name")
