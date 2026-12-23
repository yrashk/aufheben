"""Compare actual calls to a user predicate, including every shrinking attempt."""
import json
import oracle


def cases():
    for seed in (123, 42, 98711346, 7892347, 234789):
        for lo, hi, threshold in [(-100, 100, 17), (0, 10, 1), (2, 99, 32), (-500, 1000, 273)]:
            program = dict(kind='integer', lo=lo, hi=hi, fail_at=threshold)
            run = oracle.record(program, seed, 60)
            assert run['result']['status'] == 'fail'
            assert run['result']['draws'] == [threshold]
            yield dict(program=program, seed=seed, budget=60, run=run)


def packets():
    """A positive suffix is lost when shrinking the count to one."""
    for hi, seed in [(2, 7), (3, 10), (4, 23), (5, 89), (6, 38), (7, 45),
                     (8, 45), (9, 45), (10, 45), (10, 2)]:
        p = dict(kind='counted-sum', lo=0, hi=hi, sized=False, fail_at=1)
        run = oracle.record(p, seed, 1)
        n, first, *rest = run['trace'][0]['draws']
        assert n == 1 + len(rest) and first == 0 and sum(rest) > 0
        assert run['result']['draws'] == [1, 1]
        assert any(e['draws'] == [1, 0] and e['verdict'] == 'pass' for e in run['trace'])
        yield dict(program=p, seed=seed, budget=1, run=run)


if __name__ == '__main__':
    for case in cases():
        print(json.dumps(case))
    for case in packets():
        print(json.dumps(case))
