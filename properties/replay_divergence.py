"""The first incompatible choice is reported only if no attempt fails."""
import argparse
import json

from reference import g, h
from stacked_replay import ZERO, compare_rows


def shapes(seed):
    rows = []

    def draw(tc):
        hi = tc.draw(g.integers(2, 128))
        width = tc.draw(g.integers(1, 6))
        cut = tc.draw(g.integers(0, width-1))
        depth = tc.draw(g.integers(0, 3))
        path = [tc.draw(g.integers(0, 2)) for _ in range(depth)]
        rows.append(dict(hi=hi, width=width, cut=cut, path=path,
                         seed=tc.draw(g.integers(0, 2**32-1)), budget=tc.draw(g.integers(1, 25))))

    h.run(draw, seed=seed, test_cases=12, phases=[h.Phase.generate], database=None)
    if len(rows) != 12:
        raise ValueError("missing generated shapes")
    return rows


def recording(p):
    blobs, values = [], []
    integer = g.integers(0, p['hi'])

    def fail(tc):
        values.clear()
        for sibling in p['path']:
            values.append(tc.draw(integer))
            for _ in range(sibling):
                tc.clone()
            tc = tc.clone()
        values.extend(tc.draw(integer) for _ in range(p['width']))
        raise ValueError('save')

    try:
        h.run(fail, seed=p['seed'], test_cases=1, database=None, phases=[h.Phase.generate],
              print_blob=True, reproducer=lambda blob: blobs.append(blob) or blob)
    except ValueError as exc:
        if exc.args != ('save',):
            raise
    blob, = blobs
    if len(values) != len(p['path']) + p['width']:
        raise ValueError('incomplete recording')
    return blob, values


def probes(seed):
    minimal = dict(seed=0, budget=1, hi=0, width=1, cut=0, path=[], blob=ZERO, quiet=False)
    yield 'F279', dict(minimal, actions=['kind'] * 4), [0]
    yield 'F280', dict(minimal, actions=['clone_fail'] * 4), [0]
    for shape in shapes(seed):
        blob, values = recording(shape)
        for name, actions in [
            ('exhausted', ['end', 'kind', 'pass', 'bounds']),
            ('bounds', ['reject', 'bounds', 'end', 'pass']),
            ('kind', ['kind', 'end', 'reject', 'pass']),
            ('clone_draw', ['clone_draw'] * 4),
            ('clone_parent', ['clone_parent'] * 4),
            ('clone_return', ['clone_return'] * 4),
            ('clone_fail', ['clone_fail'] * 4),
            ('retry', ['end', 'bounds', 'reject', 'fail']),
            ('quiet', ['end', 'kind', 'pass', 'bounds']),
            ('compatible', ['reject', 'pass'] * 2),
        ]:
            yield name, dict(shape, blob=blob, actions=actions, quiet=name == 'quiet'), values


def expected(p, values):
    first = None
    calls = []
    for action in p['actions']:
        pos = p['width'] if action == 'end' else p['cut']
        seen = values[:len(p['path']) + pos]
        calls.append(seen)
        if action.startswith('clone'):
            seen.append('cloned')
        if action in ('fail', 'clone_fail'):
            return dict(calls=calls, lines=[], status=['reproduced'])
        if first is None and action not in ('pass', 'reject'):
            first = pos
    if len(calls) != 4:
        raise ValueError('incomplete replay')
    lines = []
    if first is not None and not p['quiet']:
        stream = f" of stream {p['path']}" if p['path'] else ''
        lines.append("the failure blob did not reproduce: a replay's draws left the recorded choices "
                     f"at position {first}{stream}, so the test does not always draw as it did "
                     "when the blob was recorded")
    return dict(calls=calls, lines=lines, status='miss')


def run(seed, subset=None):
    rows = []
    tapes = {}
    for name, program, values in probes(seed):
        if subset in (None, name):
            rows.append((name, program))
            if tapes.setdefault(program['blob'], values) != values:
                raise ValueError('conflicting recording')
    if not rows:
        raise ValueError('unknown subset')
    return compare_rows('python-replay-divergence', seed, rows, lambda p: expected(p, tapes[p['blob']]))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed', type=int, default=1475001)
    parser.add_argument('--subset')
    args = parser.parse_args()
    print(json.dumps(run(args.seed, args.subset), indent=2))
