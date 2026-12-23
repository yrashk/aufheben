"""Exercise every positive first reading above one, with and without a matching count."""
from matrix import oracle
from total_unit import cycle, main


def programs(seed):
    wanted = {(x, equal) for x in range(2, 11) for equal in (True, False)}
    p = dict(kind='counted-sum', lo=0, hi=10, sized=False, fail_at=1, shrink=False)
    for offset in range(4096):
        start = (seed + offset) % 2**64
        packet = oracle.record(p, start, 1)['trace'][0]['draws']
        if len(packet) < 2:
            continue
        n, x = packet[:2]
        key = x, x == n
        if key in wanted:
            wanted.remove(key)
            yield start, key
        if not wanted:
            return
    raise ValueError(f'missing reading/count combinations: {sorted(wanted)}')


def examples(seed):
    cases = []
    for start, (x, equal) in programs(seed):
        for name, case, run in cycle(start, 10, 1, False, lower=True):
            n, first = run['trace'][0]['draws'][:2]
            if first != x or (first == n) != equal:
                raise ValueError('failed to exercise the selected prefix')
            cases.append((('same-' if equal else 'different-') + name, case, run))
    return cases


if __name__ == '__main__':
    main(examples, 8423333)
