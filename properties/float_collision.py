"""Locate the binary32 overflow threshold and distinguish equal projections."""
import hashlib
import json
import struct

from affine_history import run_campaign
from float_transfer import SIGN, valid, stale
import reference as ref

MASK = (1 << 52) - 1
HALF = 1 << 51
LIMIT = float.fromhex('0x1.fffffep127')
EDGE = 0x47effffff0000000  # midpoint between f32::MAX and 2**128


def project(raw, lo=-LIMIT, hi=LIMIT):
    # These inputs all overflow. Keep the two binary64 operations separate.
    scale = (raw & MASK) / MASK
    mapped = min(hi, max(lo, lo + (hi - lo)*scale))
    narrowed, = struct.unpack('<f', struct.pack('<f', mapped))
    return struct.unpack('<Q', struct.pack('<d', narrowed))[0]


def examples(seed):
    rows = []

    def draw(tc):
        rows.append(dict(exponent=tc.draw(ref.g.integers(128, 1022)),
                         mantissa=tc.draw(ref.g.integers(1, MASK)),
                         bound=tc.draw(ref.g.integers(1, 2**24)),
                         reverse=tc.draw(ref.g.booleans()), tail=tc.draw(ref.g.booleans())))

    ref.h.run(draw, seed=seed, test_cases=12, phases=[ref.h.Phase.generate], database=None)
    if len(rows) != 12:
        raise ValueError('incomplete overflow examples')
    return rows


def probes(exponent, mantissa, bound, reverse, tail):
    def pair(name, a, b):
        return valid(name, [b, a] if reverse else [a, b], tail)

    pos = (1024 + exponent) << 52
    neg = SIGN | ((1023 + exponent) << 52)
    x, y = pos | mantissa, neg | mantissa
    yield pair('raw', (x, 64, x, None), (y, 64, y, None))
    collision = pair('collision', (x, 32, project(x), None), (y, 32, project(y), None))
    yield collision
    yield stale('sign', collision, int(not reverse), lo=0)
    yield pair('clipped', (x, 32, project(x, lo=bound), bound),
               (y, 32, project(y, hi=-bound), None, -bound))
    # With a full mantissa the intermediate negative-side sum becomes zero.
    # Clamping must restore the ceiling, even after losing its low bits.
    ceiling = struct.unpack('<Q', struct.pack('<d', -float(bound)))[0]
    yield pair('clamp', (pos | MASK, 32, 0x47efffffe0000000, bound),
               (neg | MASK, 32, ceiling, None, -bound))
    yield valid('scalar', [(neg | MASK, 32, ceiling, None, -bound)])
    yield valid('minus_zero', [(neg | MASK, 32, SIGN, None, -0.0)])
    yield valid('plus_zero', [(neg | MASK, 32, 0, None, 0.0)])
    # Adjacent fractions straddling 1/2 give exactly -2**76 and +2**76.
    yield pair('cancel', (pos | (HALF-1), 32, 0xc4b0000000000000, None),
               (neg | HALF, 32, 0x44b0000000000000, None))
    for name, sign in [('positive', 0), ('negative', SIGN)]:
        yield pair(name, (sign | (EDGE-1), 32, sign | 0x47efffffe0000000, None),
                   (sign | EDGE, 32, 0x47efffffa0000000, None))


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1578293, __doc__)
