"""Compare F69 callback histories and failure replay in original Rust and Python."""
import argparse
from collections import Counter
import json
from pathlib import Path
import subprocess

from run import DEFAULT, ROOT, command, difference, expected, request
from recheck import cases
import oracle


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=DEFAULT)
    cache = parser.parse_args().cache.resolve()
    if (oracle.h.__version__, oracle.h._native.version()) != ("0.6.1", "0.53.8"):
        raise RuntimeError("use the pinned Python oracle")
    counts = Counter()
    with subprocess.Popen(command("rust", cache), cwd=cache, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as worker:
        identity = json.loads(worker.stdout.readline())
        if identity != dict(core="0.53.8", binding="0.54.8"):
            raise RuntimeError(identity)
        for name in ("shifted-divisible", "ocaml-shifted-divisible-second",
                     "shifted-divisible-verified"):
            data = json.loads((ROOT / "properties/reports" / (name + ".json")).read_text())
            for origin, case in cases(data, ["shifted-divisible"]):
                run = oracle.record(case["program"], case["seed"], case["budget"])
                counts[origin] += 1
                counts["callbacks"] += len(run["trace"])
                for replay in (False, True):
                    payload = case
                    if replay:
                        if run["result"]["status"] != "fail":
                            continue
                        payload = dict(case, blob=run["result"]["blob"])
                        counts["replays"] += 1
                    actual = request(worker, payload)
                    if diff := difference(expected(run, False, replay), actual):
                        raise RuntimeError((name, case, replay, diff))
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError("original Rust worker failed")
    print(json.dumps(dict(identity=identity, counts=counts), sort_keys=True))


if __name__ == "__main__":
    main()
