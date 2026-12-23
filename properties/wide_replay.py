"""Replay signed integers beyond 128 bits under changes to the domain and failure window."""
import argparse
import base64
from concurrent.futures import ThreadPoolExecutor
from contextlib import redirect_stderr
import hashlib
import io
import json
from pathlib import Path
import shlex
import subprocess
import zlib

from conformance import difference, request
from counted_replay import oracle_check
from mixed_campaign import payload
import reference as ref


def tape(x, extra=0):
    n = (x if x >= 0 else ~x).bit_length() // 8 + 1 + extra
    return b'\1\0\0\0\0\x0a' + n.to_bytes(4, 'little') + x.to_bytes(n, 'little', signed=True)


def envelope(raw, compressed=False):
    return base64.b64encode(b'\1' + zlib.compress(raw) if compressed else b'\0' + raw).decode()


def event(p, x, verdict):
    constraints = dict(min_value=p['lo'], max_value=p['hi'], weights=None, shrink_towards=0)
    node = dict(type='integer', value=x, was_forced=False, constraints=constraints)
    return ref.encode(dict(phase='final', verdict=verdict, draws=[x], choice_nodes=[node]))


def suffixes(raw):
    # Reuse the very same bytes with a different declared record count.
    # The clone holds a Boolean, a wide integer and two raw code points.
    child = (b'\x05' + (3).to_bytes(4, 'little') + b'\x01\x01' + raw[4:]
             + b'\x04' + (2).to_bytes(4, 'little') + b'A\0\0\0\0\xd8\0\0')
    declared = (2).to_bytes(4, 'little') + raw[4:] + child
    yield 'complete_child', declared, 'fail'
    yield 'short_child', declared[:-1], None
    yield 'undeclared_child', raw + child[:-1], 'fail'


def streams(raw):
    first = zlib.compress(raw)
    # The second stream holds a different integer, so using it is observable.
    second = zlib.compress(tape(0))
    for name, data, outcome in [
        ('original', first, 'fail'),
        ('extra_byte', first + b'X', 'fail'),
        ('second_stream', first + second, 'fail'),
        ('missing_checksum', first[:-1], None),
        ('wrong_checksum', first[:-1] + bytes([first[-1] ^ 1]), None),
    ]:
        yield name, base64.b64encode(b'\1' + data).decode(), outcome


def probes(case, suffix=False, compressed_stream=False):
    seed = case['seed']
    p = dict(case['program'], fail_at=case['program']['lo'])
    run = ref.record(p, seed, budget=1, phases=(ref.h.Phase.generate,))
    blob = run['result']['blob']
    x, = run['result']['draws']
    raw = tape(x)
    if not p['lo'] <= x <= p['hi'] or payload(blob) != raw or difference(
            ref.encode(run['trace'][-1]), event(p, x, 'fail')):
        raise ValueError(('invalid reference failure', case))
    same = dict(p, fail_at=x, fail_through=x)
    variants = [
        ('original', p, blob, 'fail'),
        ('raw', same, envelope(raw), 'fail'),
        ('compressed', same, envelope(raw, True), 'fail'),
        ('extended', same, envelope(tape(x, 2)), 'fail'),
        ('singleton', dict(same, lo=x, hi=x), blob, 'fail'),
        ('raise_floor', dict(p, fail_at=x+1), blob, 'pass'),
        ('lower_ceiling', dict(p, fail_at=x-2, fail_through=x-1), blob, 'pass'),
        ('exclude_low', dict(same, lo=x+1, hi=x+2), blob, None),
        ('exclude_high', dict(same, lo=x-2, hi=x-1), blob, None),
        ('truncated', same, envelope(raw[:-1]), None),
    ]
    if suffix:
        variants = [('original', p, blob, 'fail')]
        for label, body, outcome in suffixes(raw):
            for compressed in (False, True):
                name = label + ('_compressed' if compressed else '_raw')
                variants.append((name, same, envelope(body, compressed), outcome))
    if compressed_stream:
        variants = [(name, same, encoded, outcome) for name, encoded, outcome in streams(raw)]
    for name, program, encoded, verdict in variants:
        if verdict is None and name not in ('exclude_low', 'exclude_high'):
            with redirect_stderr(io.StringIO()):
                try:
                    ref.record(program, seed, encoded)
                except ref.h.InvalidArgument:
                    pass
                else:
                    raise ValueError('reference accepted malformed recording')
        else:
            oracle_check(program, seed, encoded, [x] if verdict == 'fail' else None)
        req = dict(op='replay', program=ref.encode(program), blob=encoded)
        yield name, req, event(program, x, verdict) if verdict else None, raw


def mismatch(response, expected, raw):
    if expected is None:
        if not isinstance(response.get('error'), str) or not response['error'] or 'event' in response:
            return 'accepted incompatible recording'
        return
    if 'error' in response:
        return ['worker error', str(response['error'])[:160]]
    delta = difference(expected, response.get('event'))
    if delta:
        return delta
    try:
        if payload(response['blob']) != raw:
            return 'changed choice bytes'
    except (KeyError, ValueError, TypeError, zlib.error):
        return 'invalid returned tape'


def measure(command, examples, control='original'):
    groups = {}
    matched = 0
    with subprocess.Popen(shlex.split(command), text=True, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as worker:
        for index, variants in enumerate(examples):
            ok = True
            original = False
            for name, req, expected, raw in variants:
                row = groups.setdefault(name, dict(matched=0, differences=0, untested=0))
                if expected is None and not original:
                    row['untested'] += 1
                    continue
                diff = mismatch(request(worker, req), expected, raw)
                if name == control:
                    original = not diff
                if diff:
                    row['differences'] += 1
                    row.setdefault('first', dict(index=index, difference=diff))
                    ok = False
                else:
                    row['matched'] += 1
            matched += ok
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(command)
    return dict(matched=matched, groups=groups)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    subset = parser.add_mutually_exclusive_group()
    subset.add_argument('--streams', action='store_true', help='check zlib checksum and stream boundaries')
    subset.add_argument('--suffix', action='store_true', help='check declared and trailing nested records')
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    commands = dict(args.worker)
    if len(commands) != len(args.worker):
        parser.error('duplicate worker')
    report = dict(hegeltest=ref.h.__version__, libhegel=ref.h._native.version(),
                  revision=subprocess.check_output(['git','rev-parse','HEAD'], text=True).strip(),
                  sources={}, workers={})
    examples = []
    for side in ('near', 'far'):
        path = Path(__file__).parent / 'reports' / f'translate-integer-{side}.json'
        data = path.read_bytes()
        source = json.loads(data)
        if any(source[k] != report[k] for k in ('hegeltest', 'libhegel')):
            raise ValueError('different oracle')
        report['sources'][path.name] = dict(start=len(examples), count=len(source['examples']),
                                          sha256=hashlib.sha256(data).hexdigest())
        examples.extend(list(probes(row['case'], args.suffix, args.streams)) for row in source['examples'])
    with ThreadPoolExecutor(max_workers=3) as pool:
        tasks = {key: pool.submit(measure, cmd, examples) for key, cmd in commands.items()}
        for key, task in tasks.items():
            result = report['workers'][key] = task.result()
            print(key, result['matched'], '/', len(examples), flush=True)
    args.out.write_text(json.dumps(report, indent=2, sort_keys=True)+'\n')


if __name__ == '__main__':
    main()
