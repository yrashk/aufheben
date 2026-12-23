"""Vary the valid-case goal and the early health check on a common draw stream."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

from matrix import h, oracle, ref, run_matrix


def programs(seed):
    # Same 59th call, opposite sides of the health-check boundary.
    rows = [('nine-valid', 12, -100, 100, 6), ('ten-valid', 28, -100, 100, 21),
            ('none-valid', 7, 1, 1, 2), ('partial', 7, 1, 1000, 1000)]

    def draw(tc):
        width = tc.draw(ref.g.integers(4, 200))
        rows.append(('generated', seed ^ tc.draw(ref.g.integers(0, 2**64-1)),
                     -width, width, tc.draw(ref.g.integers(2, width))))

    h.run(draw, seed=seed, test_cases=6, phases=[h.Phase.generate], database=None)
    if len(rows) != 10 or len(set(rows)) != 10:
        raise ValueError('expected six distinct generated programs')
    return rows


def validate(p, budget, run):
    accepted = discarded = 0
    reason = None
    for e in run['trace']:
        if reason:
            raise ValueError('continued after stopping condition')
        raw, = e['choice_nodes']
        x = raw['value']
        if type(x) is not int or not p['lo'] <= x <= p['hi']:
            raise ValueError('invalid integer')
        value = p.get('scale', 1) * x + p.get('offset', 0)
        reject = value % p['multiple_of'] != 0
        node = dict(type='integer', value=x, was_forced=False,
                    constraints=dict(min_value=p['lo'], max_value=p['hi'], shrink_towards=0, weights=None))
        if e != dict(phase='generate', draws=[value], choice_nodes=[node],
                     verdict='reject' if reject else 'pass'):
            raise ValueError('wrong observation')
        accepted += not reject
        discarded += reject
        if accepted == budget:
            reason = 'pass'
        elif not p['suppress_filter'] and accepted < 10 and discarded == 50:
            reason = 'health_check'
        elif discarded > 458 + 100 * accepted:
            reason = 'pass' if accepted else 'unsatisfiable'
    expected = dict(status=reason)
    if reason == 'health_check':
        expected['check'] = 'filter_too_much'
    if not reason or run['result'] != expected:
        raise ValueError('stopped early or wrong result')
    return accepted, discarded


def schedule(name, seed, lo, hi, divisor):
    base = dict(kind='integer', lo=lo, hi=hi, multiple_of=divisor)
    longest = None
    for budget in (11, 10, 9, 1):
        for suppress in (True, False):
            p = dict(base, suppress_filter=suppress)
            run = oracle.record(p, seed, budget)
            counts = validate(p, budget, run)
            events = run['trace']
            if longest is None:
                longest = events
                if events[0]['draws'] != [max(lo, min(0, hi))]:
                    raise ValueError('wrong first choice')
            if budget == 1:
                # One requested success bypasses the deterministic initial trial.
                # Exhaustion may cut the longer run short, so compare the overlap.
                n = min(len(events), len(longest)-1)
                if not n or events[:n] != longest[1:n+1]:
                    raise ValueError('changed random stream at budget one')
            elif events != longest[:len(events)]:
                raise ValueError('suppression or budget changed the common prefix')
            if budget == 11:
                anchors = {'nine-valid': (11, 51) if suppress else (9, 50),
                           'ten-valid': (11, 58),
                           'none-valid': (0, 459 if suppress else 50),
                           'partial': (2, 659) if suppress else (0, 50)}
                if counts != anchors.get(name, counts):
                    raise ValueError('boundary no longer reached')
            yield name, ref.encode(dict(program=p, seed=seed, budget=budget)), ref.encode(
                dict(trace=events, result=run['result']))


def examples(seed, subset=None):
    rows = [row for row in programs(seed) if subset in (None, row[0])]
    if not rows:
        raise ValueError('unknown subset')
    return [case for row in rows for case in schedule(*row)]

def campaign(description, generate):
    ap = argparse.ArgumentParser(description=description)
    ap.add_argument('--worker', nargs=2, action='append', metavar=('ID','COMMAND'), required=True)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--seed', type=int, default=935507)
    ap.add_argument("--subset")
    args = ap.parse_args()
    data = dict(hegeltest=h.__version__, libhegel=h._native.version(), seed=args.seed,
                revision=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),
                workers={})
    cases = generate(args.seed, args.subset)
    data['sha256'] = hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()
    return run_matrix(args, data, cases)


if __name__ == '__main__':
    raise SystemExit(campaign(__doc__, examples))
