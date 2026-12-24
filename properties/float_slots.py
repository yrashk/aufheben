"""Exchange equal-valued float and integer slots, then force and reread a Boolean."""
import hashlib
import json
import struct
import zlib

from affine_history import run_campaign
from conformance import difference
from float_transfer import float_node, stale, reference, ref
from wide_replay import envelope, tape


def examples(seed):
    rows = []
    def draw(tc):
        rows.append(dict(value=tc.draw(ref.g.integers(1, 127)) * (-1 if tc.draw(ref.g.booleans()) else 1),
                         reverse=tc.draw(ref.g.booleans()),
                         forced=tc.draw(ref.g.booleans()),
                         tail=tc.draw(ref.g.booleans()),
                         compressed=tc.draw(ref.g.booleans())))
    ref.h.run(draw, seed=seed, test_cases=12, database=None, phases=[ref.h.Phase.generate])
    if len(rows) != 12:
        raise ValueError('incomplete slot histories')
    return rows


def probes(value, reverse, forced, tail, compressed):
    word, = struct.unpack('<Q', struct.pack('<d', value))
    adjacent = word+1
    index = int(reverse)
    integer = (dict(kind='integer', lo=-128, hi=128), value,
               dict(type='integer', value=value, was_forced=False,
                    constraints=dict(min_value=-128, max_value=128, weights=None, shrink_towards=0)),
               tape(value)[4:])

    def boolean(x, force=False):
        p = float(x) if force else 0.5
        return (dict(kind='weighted', p=p) if force else dict(kind='boolean'), x,
                dict(type='boolean', value=x, was_forced=force, constraints=dict(p=p)), bytes([1,x]))

    def control(name, raw, width, replace=False, reread=False):
        first = (dict(kind='float', width=width), ['f64', f'{raw if width==64 else word:016x}'],
                 float_node(raw, width), struct.pack('<BQ', 2, raw))
        if replace or reread:
            first = boolean(forced, replace)
        fields = [first, integer]
        if reverse:
            fields.reverse()
        fields.append(boolean(tail))
        parts, values, nodes, records = map(list, zip(*fields))
        body = struct.pack('<I', 3) + b''.join(records)
        output = envelope(body, len(zlib.compress(body)) < len(body))
        if replace:
            records[index] = struct.pack('<BQ', 2, raw)
        blob = envelope(struct.pack('<I', 3) + b''.join(records), compressed)
        program = dict(kind='tuple', parts=parts)
        event = dict(draws=[values], choice_nodes=nodes, phase='final', verdict='fail')
        actual, _ = reference(dict(program=program, seed=0), blob)
        if difference(event['draws'], actual['draws']) or actual['verdict'] != 'fail':
            raise ValueError((name, event, actual))
        return name, dict(op='replay', program=program, blob=blob), ref.encode(
            dict(trace=[event], result=dict(blob=output)))

    exact = control('equal', word, 32)
    yield exact
    yield control('adjacent', adjacent, 32)
    yield control('wide', adjacent, 64)
    yield stale('as_integer', exact, index, kind='integer', lo=-128, hi=128)
    yield stale('as_float', exact, 1-index, kind='float', width=32)
    yield control('forced', adjacent, 32, replace=True)
    yield control('reread', adjacent, 32, reread=True)


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1584101, __doc__)
