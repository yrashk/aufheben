"""Run from properties after building the native Ada worker."""
import random
import subprocess
import unittest
from pathlib import Path

from wide_replay import envelope, event, mismatch, oracle_check, ref, request, tape

WORKER = Path(__file__).resolve().parents[1] / 'implementations/ada/build/worker'


class AdaRecordings(unittest.TestCase):
    def test_long_signed_choices(self):
        rng = random.Random(127258)
        values = []
        for _ in range(160):
            width = rng.choice([7, 8, 9, 63, 64, 127, 128, 1024, 2048, 4096, 8192])
            values.append(rng.getrandbits(width) * rng.choice([1, -1]))
        # Keep the process open across the GNAT limb limit and a small control.
        values.extend([2**6432 - 1, 2**6432, -2**6432, 0])
        with subprocess.Popen([WORKER], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              text=True) as worker:
            for i, x in enumerate(values):
                p = dict(kind='integer', lo=x-1, hi=x+1, fail_at=x)
                blob = envelope(tape(x, i % 3), i % 2)
                oracle_check(p, i, blob, [x])
                response = request(worker, dict(op='replay', program=ref.encode(p), blob=blob))
                self.assertIsNone(mismatch(response, event(p, x, 'fail'), tape(x)), i)
            worker.stdin.close()
            self.assertEqual(worker.wait(), 0)

    def test_long_filtered_repair(self):
        with subprocess.Popen([WORKER], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              text=True) as worker:
            for x in [2**6432, -3*2**8192, 3*2**8192, 6]:
                blob = envelope(tape(x), 0)
                for delta, verdict in enumerate(('fail', 'pass')):
                    p = dict(kind='integer', lo=x-1, hi=x+1, fail_at=x+delta,
                             even_only=True, multiple_of=2 if x == 2**6432 else 3)
                    response = request(worker, dict(op='replay', program=ref.encode(p), blob=blob))
                    self.assertIsNone(mismatch(response, event(p, x, verdict), tape(x)), delta)
            worker.stdin.close()
            self.assertEqual(worker.wait(), 0)
