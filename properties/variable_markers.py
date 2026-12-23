"""Move the forced and ordinary marker boundaries on a signed list."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from functools import lru_cache
import hashlib
import json
from pathlib import Path
import subprocess

from counted_replay import oracle_check
from list_prefix import measure
from mixed_campaign import payload
from pair_replay import body
from tree_markers import TRUE, FALSE
from wide_replay import envelope
import reference as ref


def examples(seed):
    rows = []
    def draw(tc):
        low = tc.draw(ref.g.integers(0, 8))
        high = tc.draw(ref.g.integers(low+1, 16))
        bound = tc.draw(ref.g.sampled_from((2, 128, 129, 32768)))
        values = tc.draw(ref.g.lists(ref.g.integers(-bound, bound-1), min_size=high, max_size=high))
        rows.append(dict(low=low, high=high, bound=bound, values=values,
                         cut=tc.draw(ref.g.integers(low, high-1))))
    ref.h.run(draw, seed=seed, test_cases=24, database=None, phases=[ref.h.Phase.generate])
    return rows


def records(xs):
    return [part for x in xs for part in (TRUE, body([x])[4:])] + [FALSE]


def tape(parts):
    return len(parts).to_bytes(4, 'little') + b''.join(parts)


@lru_cache(None)
def canonical(xs):
    g = ref.g
    parts = [part for x in xs for part in (g.weighted_booleans(1.), g.integers(x, x))]
    gen = g.tuples(*parts, g.weighted_booleans(0.))
    result = ref.record(dict(kind='list'), 0, generator=gen, fail_always=True, budget=1)['result']
    if payload(result['blob']) != tape(records(xs)):
        raise ValueError('reference writer changed the marker sequence')
    return result['blob']


def expected(p, xs, passing):
    a, b = p['minimum'], p['maximum']
    probability = 1 - 1/(2 + min(max(a, 5), (b-a)/2))
    nodes = []
    for i in range(len(xs)+1):
        nodes.append(dict(type='boolean', constraints=dict(p=probability),
                          value=i < len(xs), was_forced=i < a or i == b))
        if i < len(xs):
            nodes.append(dict(type='integer', value=xs[i], was_forced=False,
                              constraints=dict(min_value=p['lo'], max_value=p['hi'],
                                               shrink_towards=0, weights=None)))
    event = dict(phase='final', verdict='pass' if passing else 'fail', draws=[xs], choice_nodes=nodes)
    return dict(trace=[event], result=dict(blob=canonical(tuple(xs))))


def probes(low, high, bound, values, cut):
    p = dict(kind='list', minimum=low, maximum=high, lo=-bound, hi=bound-1)
    full = records(values)
    changed = full.copy()
    for i in range(low):
        changed[2*i] = FALSE if i % 2 else body([-1])[4:]
    changed[-1] = body([1])[4:]
    stop = changed.copy()
    stop[2*cut] = FALSE
    more = dict(p, minimum=cut+1) if cut+1 < high else dict(p, minimum=cut+1, maximum=high+1)
    # With one more required item the former stop becomes a forced continuation.
    # End explicitly after that item, even if it is now the last allowed one.
    resume = stop[:2*(cut+1)] + [FALSE]
    for name, program, parts, size, passing in (
        ('full', p, full, high, False),
        ('replace', p, changed, high, False),
        ('omit', p, changed[:-1], high, False),
        ('stop', p, stop, cut, False),
        ('outside', p, stop, cut, True),
        ('resume', more, resume, cut+1, False),
        ('missing', p, stop[:2*cut], None, False),
        ('kind', p, stop[:2*cut]+[body([0])[4:]], None, False),
        ('element', p, [TRUE, FALSE]+full[2:], None, False),
    ):
        xs = values[:size]
        total = sum(xs)
        program = dict(program, fail_at=total-1, fail_through=total-int(passing))
        result = expected(program, xs, passing) if size is not None else None
        for compressed in (False, True):
            blob = envelope(tape(parts), compressed)
            oracle_check(program, 0, blob, None if passing or result is None else [xs])
            yield name, dict(op='replay', program=program, blob=blob), result


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    parser.add_argument('--seed', type=int, default=8423141)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    if len(dict(args.worker)) != len(args.worker):
        parser.error('duplicate worker')
    rows, cases, digest = campaign(args.seed)
    report = dict(hegeltest=ref.h.__version__, libhegel=ref.h._native.version(),
                  revision=subprocess.check_output(['git','rev-parse','HEAD'], text=True).strip(),
                  seed=args.seed, examples=rows, sha256=digest, workers={})
    with ThreadPoolExecutor(max_workers=4) as pool:
        jobs = {k: pool.submit(measure, cmd, cases) for k, cmd in args.worker}
        for key, job in jobs.items():
            groups = report['workers'][key] = job.result()
            print(key, sum(g['matched'] for g in groups.values()), '/', sum(map(len, cases)), flush=True)
    args.out.write_text(json.dumps(report, indent=2)+'\n')
