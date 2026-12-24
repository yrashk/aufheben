"""Exercise the signed scalar capability and both rejection boundaries live."""
import argparse
import shlex
import subprocess

from affine_history import measure, ref
from conformance import compare, request
from shifted_filter import campaign
from shifted_limits import campaign as limits
from signed_conversion import campaign as conversion
from cdf_window import histories as cutoff
from cdf_boundary import boundary


def verify(command):
    for generate, seed in [(boundary, 0), (cutoff, 1502107), (cutoff, 1502281),
                           (conversion, 6), (limits, 0), (campaign, 1501001), (campaign, 1501187)]:
        rows, histories, _ = generate(seed)
        expected = {name: dict(counts={'exact': len(rows)}) for name, *_ in histories[0]}
        actual = measure(command, histories)
        if actual != expected:
            raise ValueError((generate.__module__, seed, actual))

    # Only check capability refusals after the endpoint and capacity controls.
    with subprocess.Popen(shlex.split(command), stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as worker:
        p = dict(kind='integer', lo=-2**62-98304, hi=-2**62)
        expected = ref.record(p, 0, budget=1)
        result = request(worker, dict(program=p, seed=0, budget=1))
        if diff := compare(expected, result):
            raise ValueError(('former span refusal', diff))
        for lo, hi in [(-2**63-1, -2**63), (2**63-1, 2**63), (-2**62-2**37-1, -2**62)]:
            q = dict(program=dict(kind='integer', lo=lo, hi=hi), seed=0, budget=1)
            result = request(worker, ref.encode(q))
            if not result.get('error') or 'trace' in result:
                raise ValueError(('wrapped input', q, result))
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(command)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', required=True)
    verify(parser.parse_args().worker)
