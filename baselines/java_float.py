"""Replay F50 through the primitive and typed Java APIs on the original engine."""
import argparse
import base64
import json
from pathlib import Path
import struct
import subprocess

from run import command, DEFAULT, request

PAYLOAD = 0x7fff257d70174927
BLOB = base64.b64encode(struct.pack("<BIBQ", 0, 1, 2, PAYLOAD)).decode()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=DEFAULT)
    cache = parser.parse_args().cache.resolve()
    with subprocess.Popen(command("java", cache), cwd=cache, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as worker:
        identity = json.loads(worker.stdout.readline())
        if identity["core"] != "0.53.8" or identity["backend"] != "JNA":
            raise RuntimeError(identity)
        for width in (32, 64):
            for primitive in (True, False):
                p = dict(kind="float", width=width)
                if primitive:
                    p["primitive"] = True
                result = request(worker, dict(program=p, seed=0, budget=1, blob=BLOB))
                expected = PAYLOAD if primitive or width==64 else 0x7fff257d60000000
                event = dict(verdict="fail", draws=[["f64", f"{expected:016x}"]])
                if result != dict(trace=[event], status="fail"):
                    raise RuntimeError((p, result))
                print(width, "primitive" if primitive else "typed", hex(expected))
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError("Java worker failed")


if __name__ == "__main__":
    main()
