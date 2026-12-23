"""Replay the same signed motif across a DEFLATE distance boundary."""
import base64
import hashlib
import json

from counted_replay import oracle_check
import reference as ref
from variable_markers import canonical, expected, records, tape


def distances(blob):
    """Inspect the reference writer's single dynamic block (RFC 1951 §3.2.7)."""
    packed = base64.b64decode(blob, validate=True)
    if packed[0] != 1:
        raise ValueError('expected compressed recording')
    bits = iter((byte >> i) & 1 for byte in packed[3:-4] for i in range(8))

    def take(n):
        return sum(next(bits) << i for i in range(n))

    def reader(widths):
        symbols = {}
        code = 0
        for width in range(1, max(widths)+1):
            code <<= 1
            for value, length in enumerate(widths):
                if length == width:
                    symbols[width, code] = value
                    code += 1

        def read():
            prefix = 0
            for width in range(1, max(widths)+1):
                prefix = 2*prefix + next(bits)
                if (width, prefix) in symbols:
                    return symbols[width, prefix]
            raise ValueError('invalid code')

        return read

    if take(3) != 5:
        raise ValueError('expected one final dynamic block')
    literals, offsets, count = take(5)+257, take(5)+1, take(4)+4
    lengths = [0]*19
    for i in [16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15][:count]:
        lengths[i] = take(3)
    width = reader(lengths)
    widths = []
    while len(widths) < literals + offsets:
        symbol = width()
        if symbol < 16:
            widths.append(symbol)
        elif symbol == 16:
            widths.extend([widths[-1]]*(3+take(2)))
        else:
            widths.extend([0]*(3+take(3) if symbol == 17 else 11+take(7)))
    literal, offset = reader(widths[:literals]), reader(widths[literals:])
    while (symbol := literal()) != 256:
        if symbol < 256:
            continue
        if 265 <= symbol < 285:
            take(1+(symbol-265)//4)
        slot = offset()
        if slot < 4:
            yield slot+1
        else:
            extra = slot//2-1
            yield 1 + ((2 + slot%2) << extra) + take(extra)


def examples(seed):
    motifs = []

    def draw(tc):
        motif = tc.draw(ref.g.lists(ref.g.integers(1 << 26, (1 << 30)-1), min_size=4, max_size=4))
        motifs.append([x if i % 2 else -x for i, x in enumerate(motif)])

    ref.h.run(draw, seed=seed, test_cases=3, database=None, phases=[ref.h.Phase.generate])
    if len(motifs) != 3:
        raise ValueError('missing motif')
    for motif in motifs:
        for distance in [1023, 1024, 1025, 1404]:
            # A marked four-byte integer occupies 12 bytes. Replace some
            # filler values by three-byte integers to set the exact gap.
            count = (distance+11)//12
            gap = [(-500000 if i < 12*count-distance else -50000000)+i for i in range(count-4)]
            yield distance, motif + gap, motif


def campaign(seed):
    cases = []
    for i, (distance, prefix, motif) in enumerate(examples(seed)):
        xs = prefix + motif
        blob = canonical(tuple(xs))
        if len(tape(records(prefix)))-6 != distance or distance not in set(distances(blob)):
            raise ValueError(('reference did not copy at requested distance', i, distance))
        checks = []
        for change, taken in [('full', xs), ('cut', prefix), ('outside', xs)]:
            passing = change == 'outside'
            program = dict(kind='list', minimum=1, maximum=len(taken), lo=-(1<<30), hi=(1<<30)-1,
                           fail_at=sum(taken)+int(passing))
            oracle_check(program, 0, blob, None if passing else [taken])
            checks.append((change, dict(op='replay', program=program, blob=blob),
                           expected(program, taken, passing)))
        cases.append((f'{i//4}-{distance}', checks))
    return cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()
