"""Replay adjacent forced flags across an ordinary flag and an affine draw."""
import hashlib
import json

from affine_history import ref, run_campaign
from forced_product import integer, product, replay


def examples(seed):
    rows = []

    def generate(tc):
        size = tc.draw(ref.g.integers(2, 8))
        x = tc.draw(ref.g.integers(-32768, 32767))
        width = tc.draw(ref.g.integers(1, 255))
        p = tc.draw(ref.g.sampled_from([0.25, 0.5, 0.75]))
        scale = tc.draw(ref.g.sampled_from([-7, 0, 3]))
        row = dict(offset=seed, size=size, x=x, width=width, p=p, scale=scale,
                   flag=tc.draw(ref.g.booleans()), nested=tc.draw(ref.g.booleans()))
        tc.assume(row not in rows)
        rows.append(row)

    ref.h.run(generate, seed=seed, test_cases=12, database=None, phases=[ref.h.Phase.generate])
    return rows


def probes(offset, size, x, width, p, scale, flag, nested, replay_seed=None):
    flags = tuple(bool(i % 2) for i in range(size))
    parts = [dict(kind='weighted', p=float(v)) for v in flags]
    nodes = [dict(type='boolean', constraints=dict(p=float(v)), was_forced=True, value=v)
             for v in flags]
    lo, hi = max(-32768, x-width), x+width
    mapped = dict(integer(lo, hi), kind='affine', scale=scale, offset=offset)
    center = [dict(kind='weighted', p=p), mapped]
    middle = (flag, x*scale+offset)
    choices = nodes + [
        dict(type='boolean', constraints=dict(p=p), was_forced=False, value=flag),
        dict(type='integer', constraints=dict(min_value=lo, max_value=hi, shrink_towards=0,
                                              weights=None), was_forced=False, value=x)
    ] + nodes
    if nested:
        program = product(product(*parts), product(*center), product(*parts))
        value = (flags, middle, flags)
        upper = (flags, (flag, middle[1]-1), flags)
    else:
        program = product(*parts, *center, *parts)
        value = (*flags, *middle, *flags)
        upper = (*flags, flag, middle[1]-1, *flags)
    prefix = [*range(size), flag, x]
    full = [*prefix, *reversed(flags)]
    for name, tape, low, high, verdict in [
            ('replace', full, value, value, 'fail'),
            ('append', prefix, value, value, 'fail'),
            ('inside', prefix, (), upper, 'pass'),
            ('prefix', full, (), value[:-1], 'pass'),
            ('longer', full, (*value, ()), (*value, ()), 'pass')]:
        q = dict(program, fail_at=low, fail_through=high)
        yield name, *replay(q, tape, choices, value, verdict, offset if replay_seed is None else replay_seed)


def campaign(seed):
    rows = examples(seed)
    histories = [list(probes(**row)) for row in rows]
    return rows, histories, hashlib.sha256(json.dumps(histories, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1498001, __doc__)
