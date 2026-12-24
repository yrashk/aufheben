"""Change forced slots while replaying the same transferred product."""
import hashlib
import json
from copy import deepcopy

from affine_history import oracle_check, ref, run_campaign
from diffuse_copy import examples, program, transferred, values
from diffuse_tuple import integer, product
from mixed_campaign import payload
from pair_replay import body


def canonical(tape):
    # A singleton generator per slot asks the pinned writer for the exact
    # envelope. Separately verify the record types, signs and lengths.
    parts, raw = [], bytearray(len(tape).to_bytes(4, 'little'))
    for x in tape:
        if type(x) is bool:
            parts.append(dict(kind='weighted', p=float(x)))
            raw.extend((1, x))
        else:
            parts.append(integer(x, x))
            raw.extend(body([x])[4:])
    run = ref.record(product(*parts), 0, budget=1, fail_always=True)
    blob = run['result']['blob']
    if payload(blob) != raw:
        raise ValueError('recording type or width changed')
    return blob


def replay(p, tape, nodes, value, verdict, seed):
    blob = canonical(tuple(tape))
    # A miss alone cannot distinguish a passing predicate from a draw error.
    original = ref.record(p, seed, blob, fail_always=True)
    if original['result']['draws'] != [value]:
        raise ValueError('wrong replay projection')
    if 'fail_at' in p:
        oracle_check(p, seed, blob, [value] if verdict == 'fail' else None)
    consumed = tuple(n['value'] for n in nodes)
    event = dict(phase='final', verdict=verdict, draws=[value], choice_nodes=nodes)
    return (ref.encode(dict(op='replay', program=p, blob=blob)),
            ref.encode(dict(trace=[event], result=dict(blob=canonical(consumed)))))


def probes(lo, width, scale, offset, seed, budget):
    p = program(lo, width, scale, offset)
    trace = ref.record(p, seed, budget=budget)['trace']
    if not transferred(trace, width):
        raise ValueError('not a transfer')
    original = trace[10]
    tape = values(original)
    nodes = original['choice_nodes']
    value, = original['draws']
    yield 'original', *replay(p, tape, nodes, value, 'fail', seed)

    changed = deepcopy(p)
    copied = deepcopy(nodes)
    for i, part in enumerate(changed['parts']):
        part['parts'][1]['p'] = float(i)
        copied[3*i+1] = dict(type='boolean', constraints=dict(p=float(i)), was_forced=True, value=bool(i))
    left, right = value
    updated = ((left[0], False, left[2]), (right[0], True, right[2]))
    yield 'swap', *replay(changed, tape, copied, updated, 'fail', seed)
    edited = list(tape)
    edited[1], edited[4] = -129, 32768
    yield 'retype', *replay(changed, edited, copied, updated, 'fail', seed)

    # The last forced choice consumes position four even without a fifth
    # source record. Extending must reconstruct the same prefix as cutting.
    prefix = deepcopy(changed)
    prefix['parts'][1]['parts'].pop()
    short = (updated[0], updated[1][:2])
    yield 'cut', *replay(prefix, tape, copied[:5], short, 'fail', seed)
    yield 'extend', *replay(prefix, tape[:4], copied[:5], short, 'fail', seed)

    upper = (updated[0], (*updated[1][:2], right[2]-1))
    for name, low, high, verdict in [
            ('exact', updated, updated, 'fail'),
            ('repair', (), upper, 'pass'),
            ('longer', (*updated, ()), None, 'pass')]:
        window = dict(changed, fail_at=low)
        if high is not None:
            window['fail_through'] = high
        yield name, *replay(window, tape, copied, updated, verdict, seed)


def campaign(seed):
    rows = examples(seed)
    histories = [list(probes(**row)) for row in rows]
    return rows, histories, hashlib.sha256(json.dumps(histories, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1497001, __doc__)
