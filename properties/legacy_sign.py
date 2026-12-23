"""Change just the signedness tag on the same V1 integer bytes."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from contextlib import redirect_stderr
import io
import json
from pathlib import Path
import subprocess

from wide_replay import envelope, event, measure, oracle_check, ref, tape


def schedules(seed, count):
    rows = []

    def body(tc):
        # Generate a common word, then project it to every legacy width.
        word = tc.draw(ref.g.integers(0, 2**128 - 1))
        compressed = tc.draw(ref.g.booleans())
        rows.append((word, compressed))

    ref.h.run(body, seed=seed, test_cases=count, database=None)
    if len(rows) != count:
        raise ValueError('incomplete schedule')
    for tag in range(5):
        bits = 8 << tag
        sign = 1 << (bits-1)
        # Include the two high-bit endpoints even for the smallest campaign.
        seen = set()
        for word, compressed in [(0, False), (sign-1, True), *rows]:
            value = sign | (word & (sign-1))
            if (value, compressed) in seen:
                continue
            seen.add((value, compressed))
            for signed in (True, False):
                yield dict(bits=bits, tag=tag if signed else tag+5, compressed=compressed,
                           word=str(value))


def probes(case, suffix=False):
    bits, tag, word = case['bits'], case['tag'], int(case['word'])
    negative = word - (1 << bits)
    x, other = (negative, word) if tag < 5 else (word, negative)
    legacy = b'\1\0\0\0\0' + bytes([tag]) + word.to_bytes(bits//8, 'little')
    both = dict(kind='integer', lo=negative, hi=word, fail_at=x, fail_through=x)
    exact = dict(both, lo=x, hi=x)
    raw = tape(x)
    variants = [
        ('original', exact, raw, 'fail'),
        ('legacy', both, legacy, 'fail'),
        ('moved_window', dict(both, fail_at=other, fail_through=other), legacy, 'pass'),
        ('other_domain', dict(both, lo=other, hi=other, fail_at=other, fail_through=other), legacy, None),
        ('short', both, legacy[:-1], None),
    ]
    if suffix:
        # A second legacy record is decoded but never consumed. Flip the
        # signedness of just that record, then corrupt its width or length.
        pair = b'\2' + legacy[1:] + legacy[4:]
        opposite = pair[:-bits//8-1] + bytes([(tag+5) % 10]) + pair[-bits//8:]
        unknown = pair[:-bits//8-1] + b'\x0b' + pair[-bits//8:]
        variants = [
            ('legacy', both, legacy, 'fail'),
            ('opposite', both, opposite, 'fail'),
            ('ignored', both, b'\1' + unknown[1:], 'fail'),
            ('bad_width', both, unknown, None),
            ('short', both, opposite[:-1], None),
        ]
    for name, program, data, verdict in variants:
        blob = envelope(data, case['compressed'])
        if name in ('short', 'bad_width'):
            with redirect_stderr(io.StringIO()):
                try:
                    ref.record(program, 0, blob)
                except ref.h.InvalidArgument:
                    pass
                else:
                    raise ValueError('invalid legacy integer decoded')
        else:
            oracle_check(program, 0, blob, [x] if verdict == 'fail' else None)
        req = dict(op='replay', program=ref.encode(program), blob=blob)
        yield name, req, event(program, x, verdict) if verdict else None, raw


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    parser.add_argument('--seed', type=int, default=1473001)
    parser.add_argument('--cases', type=int, default=32)
    parser.add_argument('--suffix', action='store_true', help='validate unconsumed legacy records')
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    if args.cases < 1 or len(dict(args.worker)) != len(args.worker):
        parser.error('expected positive count and unique workers')
    cases = list(schedules(args.seed, args.cases))
    report = dict(hegeltest=ref.h.__version__, libhegel=ref.h._native.version(),
                  revision=subprocess.check_output(['git','rev-parse','HEAD'], text=True).strip(),
                  seed=args.seed, count=args.cases, examples=cases, workers={})
    examples = [list(probes(case, args.suffix)) for case in cases]
    with ThreadPoolExecutor(max_workers=3) as pool:
        tasks = {key: pool.submit(measure, cmd, examples, 'legacy') for key, cmd in args.worker}
        for key, task in tasks.items():
            row = report['workers'][key] = task.result()
            print(key, row['matched'], '/', len(cases), flush=True)
    args.out.write_text(json.dumps(report, indent=2, sort_keys=True)+'\n')


if __name__ == '__main__':
    main()
