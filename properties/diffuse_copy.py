"""Follow copies of the first large constant into a differently constrained block."""
import hashlib
import json

from affine_history import ref, run_campaign
from diffuse_tuple import integer, product
from mapped_products import validate


def program(lo, width, scale, offset, *, flat=False):
    def block(side):
        x = dict(integer(lo, 65535), kind='affine', scale=side*scale, offset=offset+side)
        forced = dict(kind='weighted', p=float(side > 0))
        tail = integer(0, width) if side > 0 else integer(2*width, 3*width)
        return [x, forced, tail]
    left, right = block(1), block(-1)
    return product(*left, *right) if flat else product(product(*left), product(*right))


def values(event):
    return [node['value'] for node in event['choice_nodes']]


def transferred(trace, width):
    a, _, x, b, _, y = values(trace[9])
    after = values(trace[10])
    if a == 65535 and b != a and y != 2*width+1:
        return after == [a, True, x, a, False, 2*width+1]
    if b == 65535 and a != b and x != 1:
        return after == [b, True, 1, b, False, y]
    return False


def examples(seed):
    rows = []
    def generate(tc):
        lo = tc.draw(ref.g.sampled_from([32768, 49152, 65000, 65278]))
        width = tc.draw(ref.g.integers(10, 255))
        inner = tc.draw(ref.g.integers(0, 2**32-1)) ^ seed
        scale = tc.draw(ref.g.sampled_from([1, 3, 5, 7]))
        offset = tc.draw(ref.g.integers(-100, 100))
        budget = tc.draw(ref.g.integers(12, 26))
        tc.assume(all(inner != row['seed'] for row in rows))
        p = program(lo, width, scale, offset)
        tc.assume(transferred(ref.record(p, inner, budget=11)['trace'], width))
        rows.append(dict(lo=lo, width=width, scale=scale, offset=offset, seed=inner, budget=budget))

    ref.h.run(generate, seed=seed, test_cases=10, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 10:
        raise ValueError('incomplete block transfers')
    return rows


def probes(lo, width, scale, offset, seed, budget):
    full = None
    for name, n in [('copy', budget), ('cut', 10), ('constant', budget), ('flat', budget)]:
        p = program(lo, width, 0 if name == 'constant' else scale, offset, flat=name == 'flat')
        run = ref.record(p, seed, budget=n)
        nodes = validate(p, run['trace'])
        if len(nodes) != n or any(not (ns[1]['was_forced'] and ns[4]['was_forced']
                                        and ns[1]['value'] and not ns[4]['value']) for ns in nodes):
            raise ValueError('lost a forced flag or callback')
        if name == 'copy':
            if not transferred(run['trace'], width):
                raise ValueError('missing transfer')
            full = nodes
        elif name == 'constant':
            if nodes != full:
                raise ValueError('constant projection changed the raw schedule')
        elif nodes[:10] != full[:10] or (name == 'flat' and nodes[10] == full[10]):
            raise ValueError('wrong boundary for whole-block copy')
        yield name, dict(program=p, seed=seed, budget=n), ref.encode(run)


def campaign(seed):
    rows = examples(seed)
    histories = [list(probes(**row)) for row in rows]
    return rows, histories, hashlib.sha256(json.dumps(histories, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1496001, __doc__)
