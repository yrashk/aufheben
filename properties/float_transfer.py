"""Replay the same raw float choices across width and domain changes."""
import base64
import contextlib
import hashlib
import io
import json
import math
import struct
import zlib

from hegel.errors import DidNotReproduce

from affine_history import run_campaign
from conformance import difference
from mixed_campaign import reference
import reference as ref

INF = 0x7ff0000000000000
ONE = 0x3ff0000000000000
SIGN = 1 << 63
QUIET = 1 << 51


def examples(seed):
    rows = []

    def generate(tc):
        rows.append(dict(payload=tc.draw(ref.g.integers(1, QUIET-1)),
                         negative=tc.draw(ref.g.booleans()),
                         reverse=tc.draw(ref.g.booleans()),
                         odd=tc.draw(ref.g.booleans()),
                         exponent=tc.draw(ref.g.integers(128, 1023)),
                         tail=tc.draw(ref.g.booleans())))

    ref.h.run(generate, seed=seed, test_cases=12, database=None, phases=[ref.h.Phase.generate])
    if len(rows) != 12:
        raise ValueError('incomplete float transfer examples')
    return rows


def float_node(raw, width, lo=None, hi=None):
    normal, tiny = {32: (-126, -149), 64: (-1022, -1074)}[width]
    lower = -math.inf if lo is None else float(lo)
    upper = math.inf if hi is None else float(hi)
    minimum = tiny if lower < 2.0**normal and upper > -(2.0**normal) else normal

    def wire(value):
        word, = struct.unpack('<Q', struct.pack('<d', value))
        return ['float', word] if word == SIGN or not math.isfinite(value) else value

    value = (['float', raw] if (raw & ~SIGN) >= INF or raw == SIGN
             else struct.unpack('<d', struct.pack('<Q', raw))[0])
    return dict(type='float', was_forced=False, value=value,
                constraints=dict(min_value=wire(lower), max_value=wire(upper),
                                 allow_nan=lo is None and hi is None,
                                 allow_infinity=lo is None or hi is None,
                                 smallest_nonzero_magnitude=2.0**minimum))


def valid(name, fields, tail=None):
    parts, nodes, values, records = [], [], [], []
    for raw, width, projected, lo, *upper in fields:
        hi, = upper or [None]
        part = dict(kind='float', width=width)
        if lo is not None:
            part['lo'] = lo
        if hi is not None:
            part['hi'] = hi
        parts.append(part)
        nodes.append(float_node(raw, width, lo, hi))
        values.append(['f64', f'{projected:016x}'])
        records.append(struct.pack('<BQ', 2, raw))
    if tail is not None:
        parts.append(dict(kind='boolean'))
        nodes.append(dict(type='boolean', value=tail, constraints=dict(p=0.5), was_forced=False))
        values.append(tail)
        records.append(bytes([1, tail]))
    program = parts[0] if tail is None else dict(kind='tuple', parts=parts)
    body = struct.pack("<I", len(records)) + b"".join(records)
    blob = base64.b64encode(bytes([0]) + body).decode()
    packed = zlib.compress(body)
    canonical = base64.b64encode(bytes([1]) + packed).decode() if len(packed) < len(body) else blob
    event = dict(draws=values if tail is None else [values], verdict='fail',
                 phase='final', choice_nodes=nodes)
    actual, _ = reference(dict(program=program, seed=0), blob)
    # Supplied replay exposes only callback values in the pinned Python API.
    if difference(event['draws'], actual['draws']) or actual['verdict'] != 'fail':
        raise ValueError((name, event, actual))
    return name, dict(op='replay', program=program, blob=blob), ref.encode(
        dict(trace=[event], result=dict(blob=canonical)))


def stale(name, control, index, **change):
    _, req, expected = control
    parts = list(req['program']['parts'])
    parts[index] = dict(parts[index], **change)
    program = dict(kind='tuple', parts=parts)
    with contextlib.redirect_stderr(io.StringIO()):
        try:
            reference(dict(program=program, seed=0), req['blob'])
        except DidNotReproduce:
            return name, dict(req, program=program), dict(control=(req, expected), retry=True)
    raise ValueError(('expected stale replay', name, program))


def probes(payload, negative, reverse, odd, exponent, tail):
    nan = INF | payload | (SIGN if negative else 0)
    # At 1 the binary32 spacing is 2**29 binary64 steps.
    midpoint = ONE + ((3 if odd else 1) << 28)
    rounded = ONE + (int(odd) << 30)
    huge = (1023 + exponent) << 52
    yield valid('scalar', [(nan, 32, nan, None)])
    yield valid('tie', [(midpoint, 32, rounded, None)])

    def pair(name, raw, result, width=32, lo=None, bits=nan):
        fields = [(bits, width, bits, None), (raw, width, result, lo)]
        return valid(name, fields[::-1] if reverse else fields, tail)

    yield pair('wide', midpoint, midpoint, 64)
    narrow = pair('narrow', midpoint, rounded)
    yield narrow
    yield pair('quiet', midpoint, rounded, bits=nan | QUIET)
    yield stale('exclude_nan', narrow, int(reverse), lo=0)
    # The lower midpoint projects to 1.0, yet exceeds the raw upper bound.
    yield stale('raw_bound', narrow, int(not reverse), hi=1)
    yield pair('large', huge, huge, 64)
    # A zero mantissa selects the low endpoint of the finite interval.
    overflow = pair('overflow', huge, 0xc7efffffe0000000)
    yield overflow
    yield pair('floor', huge, ONE, lo=1)
    yield stale('overflow_bound', overflow, int(not reverse), hi=0)


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(**row)) for row in rows]
    digest = hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()
    return rows, cases, digest


if __name__ == '__main__':
    run_campaign(campaign, 1578101, __doc__)
