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


if __name__ == '__main__':
    for case in cases():
        print(json.dumps(case))
