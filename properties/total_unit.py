"""A positive failure can survive shortening to the first reading alone."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import subprocess

from counted_replay import validate_history
from list_prefix import canonical
from matrix import h, oracle, ref, run_matrix


def programs(seed):
    rows = [(1, 1, 1, False), (42, 2, 16, False), (4, 3, 1, True),
            (42, 5, 16, True), (38, 10, 1, False), (42, 8, 16, True)]

    def draw(tc):
        rows.append((seed ^ tc.draw(ref.g.integers(0, 2**64-1)),
                     tc.draw(ref.g.integers(1, 10)),
                     tc.draw(ref.g.integers(1, 24)), tc.draw(ref.g.booleans())))

    h.run(draw, seed=seed, test_cases=10, database=None, phases=[h.Phase.generate])
    if len(rows) != 16:
        raise ValueError('incomplete schedules')
    return rows


def validate(p, budget, run, *, lower=False):
    validate_history(p, run)
    trace = run['trace']
    generated = [e for e in trace if e['phase'] == 'generate']
    if not 1 <= len(generated) <= budget or trace[:len(generated)] != generated:
        raise ValueError('misplaced generation')
    initial = generated[-1]
    n, *xs = initial['draws']
    if (initial['verdict'] != 'fail' or not xs or (xs[0] < 2 if lower else xs[0] != 1)
            or any(e['verdict'] != 'pass' for e in generated[:-1])
            or run['result'] != dict(status='fail', draws=[1, 1], blob=canonical((1, 1)))):
        raise ValueError('unit failure required')
    rest = trace[len(generated):]
    if rest[:5] != [dict(initial, phase='unreported', choice_nodes=None)] * 5:
        raise ValueError('wrong confirmations')
    probes = rest[5:-1]
    if any(e['phase'] != 'shrink' for e in probes):
        raise ValueError('misplaced probe')
    x = xs[0]
    prefix = [[0]] + ([[1, x]] if n > 1 else []) + [[1, 0]]
    accepted = [1] if n > 1 else []
    if lower:
        # Deleting the count leaves a one-word prefix. The original
        # packet predicts an overrun only if its count matches that word.
        if x != n:
            prefix.extend([[x], [x]])
        accepted.append(len(prefix))
        prefix.append([1, 1])
    if [e['draws'] for e in probes[:len(prefix)]] != prefix:
        raise ValueError('wrong prefix reduction')
    if [i for i, e in enumerate(probes) if e['accepted']] != accepted:
        raise ValueError('wrong accepted reduction')
    # With a shared limit, changing the count invalidates the second
    # choice's bounds. Each of six rounds gets five one-reading repairs.
    rounds = 12 if lower else 6
    expected = Counter()
    for count in range(2, min(p['hi'], 6)+1):
        if count not in (2, p['hi']) and (lower or count != n):
            expected[count] += rounds
        if p['sized']:
            expected[count] += 5 * rounds
    interrupted = [e['draws'] for e in probes[len(prefix):] if e['verdict'] == 'interrupted']
    if any(len(xs) != 2 for xs in interrupted) or Counter(xs[0] for xs in interrupted) != expected:
        raise ValueError('wrong count repair schedule')
    return generated


def cycle(seed, hi, budget, sized, *, lower=False):
    base = dict(kind='counted-sum', lo=0, hi=hi, sized=sized, fail_at=1, shrink=True)
    # Select the first seed with the requested first reading. The
    # generation-only scan is independent of the candidate and shrinker.
    for offset in range(256):
        key = (seed + offset) % 2**64
        scan = oracle.record(dict(base, shrink=False), key, budget)
        packet = scan['result'].get('draws', [])
        if packet and (packet[1] >= 2 if lower else packet[1] == 1):
            break
    else:
        raise ValueError('no unit prefix')
    histories = []
    for label, p in [('positive', base), ('bounded', dict(base, fail_through=sum(packet[1:])))]:
        run = oracle.record(p, key, budget)
        if validate(p, budget, run, lower=lower) != scan['trace'][:-5]:
            raise ValueError('shrinking changed generation')
        histories.append([{k: v for k, v in e.items() if k != 'verdict'} for e in run['trace']])
        yield label, ref.encode(dict(program=p, seed=key, budget=budget)), ref.encode(
            dict(trace=run['trace'], result=run['result']))
    if histories[0] != histories[1]:
        raise ValueError('upper bound changed search')


def examples(seed):
    return [case for row in programs(seed) for case in cycle(*row)]


def main(generate=examples, default_seed=8423321):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--worker', nargs=2, action='append', metavar=('ID','COMMAND'), required=True)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--seed', type=int, default=default_seed)
    args = ap.parse_args()
    data = dict(hegeltest=h.__version__, libhegel=h._native.version(), seed=args.seed,
                revision=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),
                workers={})
    cases = generate(args.seed)
    data['sha256'] = hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()
    return run_matrix(args, data, cases)


if __name__ == '__main__':
    raise SystemExit(main())
