"""Shrink an affine failure, then change the map, filter and domain independently."""
import argparse
import base64
import zlib
from concurrent.futures import ThreadPoolExecutor
from contextlib import redirect_stderr
import hashlib
import io
import json
from pathlib import Path
import subprocess

import reference as ref
from mapped_replay import schedules
from wide_replay import envelope, event, measure, payload, suffixes, tape


def history(seed, budget, scale, offset, start, compressed):
    threshold = abs(scale) * start + offset
    p = dict(kind='affine', lo=-9, hi=9, scale=scale, offset=offset, fail_at=threshold)
    run = ref.record(p, seed, budget=budget)
    trace, failure = run['trace'], run['result']
    raw = start if scale > 0 else -start
    final = dict(event(p, raw, 'fail'), draws=[threshold])
    if (failure['status'] != 'fail' or trace[-1] != final or
            failure['draws'] != [threshold] or payload(failure['blob']) != tape(raw)):
        raise ValueError('did not shrink to the boundary')
    return dict(seed=seed, budget=budget, program=p, raw=raw, blob=failure['blob'],
                compressed=compressed, accepted=sum(e.get('accepted', False) for e in trace),
                digest=hashlib.sha256(json.dumps(trace, sort_keys=True).encode()).hexdigest())


def variants(row):
    x, p = row['raw'], row['program']
    yield 'original', p, row['blob'], 'fail'
    blob = envelope(tape(x), row['compressed'])
    # Force the mapped value to four. Every source is nonzero with magnitude below four.
    a = -p['scale']
    changed = dict(p, scale=a, offset=4-a*x, multiple_of=4, fail_at=4, fail_through=4)
    yield 'filtered', changed, blob, 'fail'
    yield 'raised', dict(changed, fail_at=5, fail_through=6), blob, 'pass'
    yield 'lowered', dict(changed, fail_at=2, fail_through=3), blob, 'pass'
    yield 'constant', dict(changed, scale=0, offset=4), blob, 'fail'
    # Five lies in the failure window. The filter must run before the assertion.
    yield 'rejected', dict(changed, offset=5-a*x, fail_at=5, fail_through=5), blob, 'reject'
    yield 'singleton', dict(changed, lo=x, hi=x), blob, 'fail'
    yield 'excluded', dict(changed, lo=4, hi=4), blob, 'diverged'


def tails(row):
    """Cross mapped replay with signed extension and unread clone boundaries."""
    _, changed, blob, outcome = next(v for v in variants(row) if v[0] == 'filtered')
    yield 'filtered', changed, blob, outcome
    extended = tape(row['raw'], 2)
    for name, body, verdict in suffixes(extended):
        encoded = envelope(body, row['compressed'])
        yield name, changed, encoded, verdict or 'malformed'
        if verdict:
            yield name + '_pass', dict(changed, fail_at=5, fail_through=6), encoded, 'pass'


def frames(row):
    """The first zlib member must stand alone, even inside a choice record."""
    _, changed, _, _ = next(v for v in variants(row) if v[0] == 'filtered')
    raw = tape(row['raw'])
    complete = next(body for name, body, _ in suffixes(raw) if name == 'complete_child')
    body = complete if row['compressed'] else raw
    first = zlib.compress(body)
    second = zlib.compress(tape(0))
    damaged = first[:-1] + bytes([first[-1] ^ 1])
    for name, data, valid in [
        ('single', first, True),
        ('extra_byte', first + b'X', True),
        ('second_stream', first + second, True),
        ('bad_second', first + damaged, True),
        ('bad_first', damaged + first, False),
        ('missing_checksum', first[:-1], False),
        ('split_record', zlib.compress(body[:-1]) + zlib.compress(body[-1:]), False),
    ]:
        blob = base64.b64encode(b'\1' + data).decode()
        yield name, changed, blob, 'fail' if valid else 'malformed'
        if valid:
            yield name + '_pass', dict(changed, fail_at=5, fail_through=6), blob, 'pass'


def probes(row, generate=variants):
    x = row['raw']
    for name, p, blob, outcome in generate(row):
        seen = []
        generator = ref.compile_generator(p)

        def prop(tc):
            y = tc.draw(generator)
            if y % p.get('multiple_of', 1):
                seen.append((y, 'reject'))
                tc.assume(False)
            if p['fail_at'] <= y <= p.get('fail_through', y):
                seen.append((y, 'fail'))
                raise ref.Counterexample(y)
            seen.append((y, 'pass'))

        expected = ref.Counterexample if outcome == 'fail' else ref.h.DidNotReproduce
        if outcome == "malformed":
            expected = ref.h.InvalidArgument
        with redirect_stderr(io.StringIO()):
            try:
                ref.h.run(prop, database=None, reproduce_blob=blob)
            except expected:
                pass
            else:
                raise ValueError('unexpected replay success')
        value = p['scale'] * x + p['offset']
        if seen != [(value, outcome)] * {'fail': 1, 'pass': 4, 'reject': 4, 'diverged': 0, 'malformed': 0}[outcome]:
            raise ValueError((name, seen))
        result = None
        if outcome in ('pass', 'fail'):
            result = dict(event(p, x, outcome), draws=[value])
        yield name, dict(op='replay', program=p, blob=blob), result, tape(x)


def samples(seed):
    return [history(*args) for args in schedules(seed, 10)]


def inputs(rows):
    return [dict(family='projection-replay', program=r['program'], seed=r['seed'], budget=r['budget'])
            for r in rows]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed', type=int, default=1473101)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--tails', action='store_true')
    mode.add_argument('--frames', action='store_true')
    parser.add_argument('--subset')
    args = parser.parse_args()
    if len(dict(args.worker)) != len(args.worker):
        parser.error('duplicate worker')
    rows = samples(args.seed)
    generate = frames if args.frames else tails if args.tails else variants
    if args.subset and args.subset not in {v[0] for v in generate(rows[0])}:
        parser.error('unknown subset for this schedule')
    control = 'complete_child' if args.tails and args.subset in (None, 'short_child') else 'filtered'
    if args.frames:
        control = 'single'
    cases = [[v for v in probes(row, generate) if args.subset in (None, v[0]) or v[0] == control]
             for row in rows]
    data = dict(seed=args.seed, examples=rows, inputs=inputs(rows), hegeltest=ref.h.__version__,
                libhegel=ref.h._native.version(), workers={},
                revision=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip())
    with ThreadPoolExecutor(max_workers=3) as pool:
        tasks = {key: pool.submit(measure, cmd, cases, control) for key, cmd in args.worker}
        for key, task in tasks.items():
            result = data['workers'][key] = task.result()
            print(key, result['matched'], flush=True)
    args.out.write_text(json.dumps(data, sort_keys=True, indent=2)+'\n')


if __name__ == '__main__':
    main()
