"""Compare replay values, consumed records and exact V1 envelopes separately."""
import argparse
import base64
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import shlex
import subprocess
import zlib

from conformance import request
from long_tapes import program
from mixed_campaign import payload
from recheck import cases, replay_difference
import reference as ref

REPORTS = Path(__file__).parent / 'reports'
SIZES = [46, 47, 48, 49, 50, 64, 127, 128, 129, 255, 256, 257, 299, 300, 301, 512, 1024]


def generated(seed, count):
    rows = []

    def draw(tc):
        width = tc.draw(ref.g.sampled_from(SIZES))
        period = tc.draw(ref.g.sampled_from([1, 2, 3, 7, 13, 31, 63, 128, 255, 256]))
        start = tc.draw(ref.g.integers(0, 255))
        negative = tc.draw(ref.g.booleans())
        rows.append(dict(program=program(width, period, start, negative),
                         seed=tc.draw(ref.g.integers(0, 2**64-1)) ^ seed, budget=1))

    ref.h.run(draw, seed=seed, test_cases=count, database=None, print_blob=False,
              phases=[ref.h.Phase.generate])
    return rows


def inputs():
    # Replay sees only the program and bytes. Retain the first seed when
    # several histories produced the same singleton.
    seen = set()
    for filename in ['short-tapes', 'long-tapes-before', 'long-tapes']:
        report = json.loads((REPORTS / (filename + '.json')).read_text())
        for _, case in cases(report, None):
            x = case['program']['lo']
            if x not in seen:
                seen.add(x)
                yield 'historical', case
    for size in SIZES:
        for period in (1, 256):
            for negative in (False, True):
                p = program(size, period, 0, negative)
                if p['lo'] not in seen:
                    seen.add(p['lo'])
                    yield 'boundary', dict(program=p, seed=0, budget=1)
    for seed, count, name in [(1474319, 96, 'generated'), (1474481, 64, 'fresh')]:
        for case in generated(seed, count):
            x = case['program']['lo']
            if x not in seen:
                seen.add(x)
                yield name, case


def decimal_edges():
    # Same binary width on either side of each decimal power. The sign
    # adds one wire character even when the signed byte count is unchanged.
    for exponent in (1022, 1023, 1024, 2441):
        for delta in (-1, 0):
            for sign in (1, -1):
                x = sign * (10**exponent + delta)
                yield 'decimal', dict(program=dict(kind='integer', lo=x, hi=x, fail_at=x),
                                      seed=0, budget=1)


def scalar_edges(side='both'):
    # Repeated low bytes can make compression profitable even at eight bytes.
    for sign, name in [(1, 'positive'), (-1, 'negative')]:
        if side not in ('both', name):
            continue
        for bit in range(48, 63):
            for delta in (-1, 0, 1):
                x = sign * ((1 << bit) + delta)
                yield 'scalar-' + name, dict(program=dict(kind='integer', lo=x, hi=x, fail_at=x),
                                             seed=0, budget=1)


def compression_edges():
    # Hold signed width fixed. Grow a repeated prefix one byte at a time
    # across the points where saving a compressed recording starts to pay.
    for size, start in ((47, 5), (48, 18), (64, 17), (301, 35)):
        for repeated in range(start, start + 5):
            tail = bytes((73*i + 53) % 256 for i in range(size - 11 - repeated))
            value = int.from_bytes(bytes(repeated) + tail + b'\x01', 'little')
            for x in (value, ~value):
                yield 'compression-edge', dict(program=dict(kind='integer', lo=x, hi=x, fail_at=x),
                                               seed=0, budget=1)


def signed_distances():
    # Repeating a marker ending in 0x80 requires an extra sign byte.
    # Its complement must end in 0xff. Both must survive compression.
    for distance in (256, 257, 384, 385, 512, 513, 768, 769, 999):
        for end in (0x7f, 0x80):
            marker = bytes(range(1, 14)) + bytes([end])
            data = marker + bytes(distance - len(marker)) + marker
            positive = int.from_bytes(data, 'little')
            for x in (positive, ~positive):
                yield 'signed-distance', dict(program=dict(kind='integer', lo=x, hi=x, fail_at=x),
                                              seed=0, budget=1)


def long_distances():
    # A single nonzero marker repeated across a zero-filled gap. The
    # additional distance slots start at 385, 513 and 769 bytes.
    marker = 0x112233445566778899aabbccddeeff
    for distance in (384, 385, 512, 513, 768, 769, 999):
        x = marker | (marker << (8*distance))
        yield 'distance', dict(program=dict(kind='integer', lo=x, hi=x, fail_at=x), seed=0, budget=1)


def suite():
    yield from inputs()
    yield from long_distances()
    yield from decimal_edges()
    yield from signed_distances()
    yield from compression_edges()


def probes(rows=None):
    for group, case in (inputs() if rows is None else rows):
        p = case['program']
        x = p['lo']
        assert p['hi'] == p['fail_at'] == x
        width = (x if x >= 0 else ~x).bit_length()//8 + 1
        body = b'\1\0\0\0\0\x0a' + width.to_bytes(4, 'little') + x.to_bytes(width, 'little', signed=True)
        run = ref.record(p, case['seed'], budget=1)
        blob = run['result']['blob']
        if payload(blob) != body or run['result']['draws'] != [x]:
            raise ValueError('incorrect signed integer recording')
        packed = base64.b64decode(blob)[0]
        alternate = base64.b64encode(b'\0'+body if packed else b'\1'+zlib.compress(body)).decode()
        if ref.record(p, case['seed'], alternate)['result']['draws'] != [x]:
            raise ValueError('alternate encoding failed to reproduce')
        expected = ref.encode(dict(trace=run['trace'][-1:], result=run['result']))
        yield group, len(body), ref.encode(p), alternate, expected


def raised_edges():
    """Move the threshold while keeping the same choices and both envelopes."""
    from counted_replay import oracle_check
    for (_, case), (_, size, _, alternate, expected) in zip(
            compression_edges(), probes(compression_edges()), strict=True):
        program = case['program']
        raised = dict(program, fail_at=program['lo'] + 1)
        # The reference signals DidNotReproduce. The portable worker must
        # additionally return the passing callback and consumed recording.
        for blob in (expected['result']['blob'], alternate):
            oracle_check(raised, case['seed'], blob, None)
        expected['trace'][0]['verdict'] = 'pass'
        yield 'raised', size, ref.encode(raised), alternate, expected


def measure(worker, probes):
    rows = {}
    with subprocess.Popen(shlex.split(worker), text=True, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as w:
        for i, (group, size, p, alternate, expected) in enumerate(probes):
            row = rows.setdefault(group, dict(exact=0, envelope=0, event=0, error=0, first={}))
            failures = {}
            for name, blob in [('canonical', expected['result']['blob']), ('alternate', alternate)]:
                answer = request(w, dict(op='replay', program=p, blob=blob))
                diff = replay_difference(expected, answer, exact_blob=True)
                if diff:
                    kind = diff['category'].split(':')[1]
                    category = kind if kind in ('error', 'envelope') else 'event'
                    failures[category] = dict(index=i, size=size, input=name, difference=diff)
            category = next((k for k in ('error', 'event', 'envelope') if k in failures), 'exact')
            row[category] += 1
            if failures:
                row['first'].setdefault(category, failures[category])
        w.stdin.close()
        if w.wait():
            raise RuntimeError(worker)
    return rows


def summary(items):
    digest = hashlib.sha256(json.dumps(items, sort_keys=True).encode()).hexdigest()
    return dict(hegeltest=ref.h.__version__, libhegel=ref.h._native.version(),
                counts=dict(Counter(row[0] for row in items)), sha256=digest)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    parser.add_argument('--out', type=Path, required=True)
    subset = parser.add_mutually_exclusive_group()
    subset.add_argument('--raised-edges', action='store_true')
    subset.add_argument('--suite', action='store_true')
    subset.add_argument('--distances', action='store_true')
    subset.add_argument('--signed-distances', action='store_true')
    subset.add_argument('--scalar-edges', nargs='?', const='both', choices=('both', 'positive', 'negative'))
    subset.add_argument('--compression-edges', action='store_true')
    subset.add_argument('--decimal', action='store_true')
    args = parser.parse_args()
    if len(dict(args.worker)) != len(args.worker):
        parser.error('duplicate worker')
    sample = (suite() if args.suite else
              scalar_edges(args.scalar_edges) if args.scalar_edges else
              compression_edges() if args.compression_edges else
              signed_distances() if args.signed_distances else
              long_distances() if args.distances else
              decimal_edges() if args.decimal else None)
    items = list(raised_edges() if args.raised_edges else probes(sample))
    report = summary(items)
    print(report, flush=True)
    report['revision'] = subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip()
    report['workers'] = {}
    with ThreadPoolExecutor(max_workers=5) as pool:
        jobs = {k: pool.submit(measure, cmd, items) for k, cmd in args.worker}
        for k, job in jobs.items():
            row = report['workers'][k] = job.result()
            print(k, sum(r['exact'] for r in row.values()), flush=True)
    args.out.write_text(json.dumps(report, indent=2)+'\n')
