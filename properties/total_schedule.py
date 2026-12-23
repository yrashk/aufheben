"""Change a packet's sum window without changing any choice before the first failure."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

from counted_replay import expected_nodes
from list_prefix import canonical
from matrix import h, oracle, ref, run_matrix


def programs(seed):
    rows = [(275, 10, 1, 1), (275, 10, 2, 14), (42, 5, 1, 16), (0, 10, 101, 16)]

    def draw(tc):
        rows.append((seed ^ tc.draw(ref.g.integers(0, 2**64-1)),
                     tc.draw(ref.g.integers(1, 10)), tc.draw(ref.g.integers(1, 5)),
                     tc.draw(ref.g.integers(1, 24))))

    h.run(draw, seed=seed, test_cases=8, phases=[h.Phase.generate], database=None)
    if len(rows) != 12:
        raise ValueError('incomplete packet schedules')
    return rows


def validate(p, budget, run):
    passed = rejected = 0
    if budget > 1 and run['trace'] and run['trace'][0]['draws'] != [0]:
        raise ValueError('missing initial empty packet')
    trace = run['trace']
    for i, event in enumerate(trace):
        n, *xs = event['draws']
        if len(xs) != n:
            raise ValueError('incomplete packet')
        total = sum(xs)
        verdict = ('reject' if total % p.get('multiple_of', 1) else
                   'fail' if p['fail_at'] <= total <= p.get('fail_through', total) else 'pass')
        if event != dict(draws=[n, *xs], phase='generate', verdict=verdict,
                         choice_nodes=expected_nodes(p, [n, *xs])):
            raise ValueError('incorrect packet or total')
        if verdict == 'fail':
            repeats = [dict(event, phase='unreported', choice_nodes=None)] * 4
            if trace[i+1:] != repeats + [dict(event, phase='final')]:
                raise ValueError('wrong failure confirmations')
            result = dict(status='fail', draws=[n, *xs], blob=canonical((n, *xs)))
            break
        passed += verdict == 'pass'
        rejected += verdict == 'reject'
        if passed < 10 and rejected >= 50:
            result = dict(status='health_check', check='filter_too_much')
        elif passed == budget or rejected > 458 + 100 * passed:
            result = dict(status='pass' if passed else 'unsatisfiable')
        else:
            continue
        if trace[i+1:]:
            raise ValueError('extra packet after stopping')
        break
    else:
        raise ValueError('stopped before budget')
    if run['result'] != result:
        raise ValueError('wrong total result')


def schedule(seed, hi, divisor, budget):
    for sized in (False, True):
        base = dict(kind='counted-sum', lo=0, hi=hi, sized=sized, shrink=False,
                    fail_at=hi*hi+1)
        if divisor != 1:
            base['multiple_of'] = divisor
        scan = oracle.record(base, seed, budget)
        trace = scan['trace']
        # Prefer a total first seen after the tenth pass, when mutations
        # can occur. Otherwise take the last newly observed passing total.
        first = {}
        for i, e in enumerate(trace):
            if e['verdict'] == 'pass':
                first.setdefault(sum(e['draws'][1:]), i)
        target = next((x for x, i in first.items()
                       if sum(e['verdict'] == 'pass' for e in trace[:i]) >= 10),
                      next(reversed(first), 0))
        for name, p in [('scan', base), ('exact', dict(base, fail_at=target, fail_through=target)),
                        ('above', dict(base, fail_at=target+1))]:
            run = scan if name == 'scan' else oracle.record(p, seed, budget)
            validate(p, budget, run)
            for i, e in enumerate(trace):
                x = sum(e['draws'][1:])
                if e['verdict'] == 'pass' and p['fail_at'] <= x <= p.get('fail_through', x):
                    if run['trace'][:i+1] != trace[:i] + [dict(e, verdict='fail')]:
                        raise ValueError('changed prefix before failure')
                    break
            else:
                if (run['trace'], run['result']) != (trace, scan['result']):
                    raise ValueError('unexpected threshold effect')
            yield name, ref.encode(dict(program=p, seed=seed, budget=budget)), ref.encode(
                dict(trace=run['trace'], result=run['result']))


def examples(seed):
    return [case for row in programs(seed) for case in schedule(*row)]

def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--worker', nargs=2, action='append', metavar=('ID','COMMAND'), required=True)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--seed', type=int, default=8423301)
    args = ap.parse_args()
    data = dict(hegeltest=h.__version__, libhegel=h._native.version(), seed=args.seed,
                revision=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),
                workers={})
    cases = examples(args.seed)
    data['sha256'] = hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()
    return run_matrix(args, data, cases)


if __name__ == '__main__':
    raise SystemExit(main())
