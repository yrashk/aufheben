"""Replay a choice near an endpoint, then exclude it without changing the tape."""
import base64
from contextlib import redirect_stderr
import io
import math
import struct

import oracle
from float_bounds import verify
from float_open import variants
from mixed_campaign import payload, reference
from reference import h


def probe(name, program, excluded, raw):
    blob = base64.b64encode(struct.pack('<BIBd', 0, 1, 2, raw)).decode()
    event, _ = reference(dict(program=program, seed=0), blob)
    # Direct replay omits observation metadata. Read the domain from a
    # generated observation, then independently validate it and the tape.
    sample = oracle.record(program, 0, 2)['trace'][0]
    node, = sample['choice_nodes']
    event = dict(event, phase='final', choice_nodes=[dict(node, value=raw)])
    oracle.validate_float(program, dict(event, phase='generate', verdict='pass'), payload(blob))
    with redirect_stderr(io.StringIO()):
        try:
            reference(dict(program=excluded, seed=0), blob)
        except h.errors.DidNotReproduce:
            pass
        else:
            raise ValueError(('excluded choice reproduced', name))
    return dict(name=name, blob=blob, program=program, excluded=excluded, event=event)


def probes():
    for width in (32, 64):
        for region in ('tiny', 'normal', 'unit'):
            for negative in (False, True):
                forms = dict(variants(width, region, 0, 2, negative))
                closed = forms['closed']
                for side in ('lo', 'hi'):
                    edge = closed[side]
                    inside = closed['hi' if side == 'lo' else 'lo']
                    flag = side + '_open'
                    excluded = dict(closed, **{flag: True})
                    label = f"{width}/{region}/{'-' if negative else '+'}/{side}"
                    for form in ('closed', 'both'):
                        yield probe(f'{label}/{form}', forms[form], excluded, edge)
                    if width == 32:
                        # One binary64 step short of the first allowed binary32
                        # value still rounds to that value. Replay must reject
                        # it even though the callback would see a legal number.
                        bits, = struct.unpack('>I', struct.pack('>f', edge))
                        step = 1 if (inside > edge) != negative else -1
                        first, = struct.unpack('>f', struct.pack('>I', bits + step))
                        short = math.nextafter(first, edge)
                        yield probe(f'{label}/short', closed, excluded, short)
                        tighter = dict(excluded, **{side: first})
                        yield probe(f'{label}/first', excluded, tighter, first)


if __name__ == '__main__':
    from boundary_campaign import run
    run(__doc__, probes, verify, 'name')
