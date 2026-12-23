"""Reflect mapped integers around a multiple and move their acceptance window."""
from filter_budget import campaign, validate
from matrix import h, oracle, ref


def programs(seed):
    rows = [('constant', 7, 1, 0, 2, 2), ('noncoprime', 12, 100, -4, 6, 11),
            ('one-case', 28, 127, 3, 2, 1)]

    def draw(tc):
        def number(low, high):
            return tc.draw(ref.g.integers(low, high))
        rows.append(('generated', seed ^ number(0, 2**64 - 1), number(2, 257),
                     number(-12, 12), number(2, 10), number(2, 13)))

    h.run(draw, seed=seed, test_cases=6, phases=[h.Phase.generate], database=None)
    if len(set(rows)) != 9:
        raise ValueError('expected six distinct generated schedules')
    return rows


def schedule(name, seed, width, scale, divisor, budget):
    for suppress in (False, True):
        original = None
        for a, b in ((scale, 0), (-scale, divisor), (scale, 1)):
            p = dict(kind='affine', lo=-width, hi=width, scale=a, offset=b,
                     multiple_of=divisor, suppress_filter=suppress)
            run = oracle.record(p, seed, budget)
            validate(p, budget, run)
            events = run['trace']
            if original is None:
                original = run
            elif b == divisor:
                # d - y is divisible by d exactly when y is.
                reflected = [dict(e, draws=[divisor - e['draws'][0]]) for e in original['trace']]
                if events != reflected or run['result'] != original['result']:
                    raise ValueError('reflection changed the choice stream or verdicts')
            else:
                # Adding one makes a formerly accepted input fail the filter.
                pairs = list(zip(original['trace'], events))
                if any(x['choice_nodes'] != y['choice_nodes'] for x, y in pairs):
                    raise ValueError('offset changed the shared random prefix')
                if not any(x['verdict'] != y['verdict'] for x, y in pairs):
                    raise ValueError('offset never changed acceptance')
            yield name, ref.encode(dict(program=p, seed=seed, budget=budget)), ref.encode(
                dict(trace=events, result=run['result']))


def examples(seed, subset=None):
    cases = [case for row in programs(seed) if subset in (None, row[0])
             for case in schedule(*row)]
    if not cases:
        raise ValueError('unknown subset')
    return cases


if __name__ == '__main__':
    raise SystemExit(campaign(__doc__, examples))
