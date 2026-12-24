"""Observe singleton index consumption through a later tuple leaf."""
import hashlib
import json

from affine_history import ref, run_campaign


def integer(lo, hi):
    return dict(kind='integer', lo=lo, hi=hi)


def product(*parts):
    return dict(kind='tuple', parts=list(parts))


def draw(program, seed):
    req = dict(program=program, seed=seed, budget=1)
    return req, ref.encode(ref.record(program, seed, budget=1))


def examples(seed):
    rows = [dict(lo=65000, end=123, seed=4, scale=1, offset=0)]

    def generate(tc):
        low = tc.draw(ref.g.integers(32768, 65278))
        end = tc.draw(ref.g.integers(10, 254))
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        scale = tc.draw(ref.g.sampled_from([-7, -1, 3, 5]))
        offset = tc.draw(ref.g.integers(-100, 100))
        tc.assume(all(inner != row['seed'] for row in rows))
        # The peer rules out choosing the endpoint category.
        high, peer = (draw(integer(low, hi), inner)[1]['trace'][0]['draws'][0]
                      for hi in (65535, 65534))
        tc.assume(high == 65535 and peer < 65531)
        rows.append(dict(lo=low, end=end, seed=inner, scale=scale, offset=offset))

    ref.h.run(generate, seed=seed, test_cases=9, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 10:
        raise ValueError('missing tuple witnesses')
    return rows


def probes(lo, end, seed, scale, offset):
    raw = integer(lo, 65535)
    tail = integer(0, end)
    req, run = draw(product(raw, tail), seed)
    event, = run['trace']
    first, second = event['choice_nodes']
    y = second['value']
    if first['value'] != 65535 or not 0 <= y <= end or event['draws'] != [[65535, y]]:
        raise ValueError('incorrect tuple choices')
    yield 'following', req, run
    mapped = dict(raw, kind='affine', scale=scale, offset=offset)
    req, nested = draw(product(product(mapped), tail), seed)
    expected = dict(event, draws=[[[65535*scale + offset], y]])
    if nested['trace'] != [expected] or nested['result'] != run['result']:
        raise ValueError('wrapping and mapping changed the draw stream')
    yield 'nested', req, nested


def campaign(seed):
    rows = examples(seed)
    histories = [list(probes(**row)) for row in rows]
    digest = hashlib.sha256(json.dumps(histories, sort_keys=True).encode()).hexdigest()
    return rows, histories, digest


if __name__ == '__main__':
    run_campaign(campaign, 1495501, __doc__)
