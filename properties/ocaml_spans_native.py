"""Compare native OCaml with both upstream element span conventions."""
import argparse
from collections import Counter
import json
from pathlib import Path
from subprocess import PIPE, Popen
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "baselines"))
from ocaml_spans import command, difference, expected, programs, request, version


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, required=True)
    args = parser.parse_args()
    cache = args.cache.resolve()
    counts = Counter()
    with Popen(command("ocaml", cache), cwd=cache, stdin=PIPE, stdout=PIPE, text=True) as original, \
         Popen([ROOT / "implementations/ocaml/_build/default/check.exe"],
               stdin=PIPE, stdout=PIPE, text=True) as native:
        identity = json.loads(original.stdout.readline())
        if identity["binding"] != "0.28.3" or identity.get("core", version("ocaml")) != "0.53.8":
            raise RuntimeError(identity)
        for origin, case, python in programs():
            seed = (case["seed"] + 2**63) % 2**64 - 2**63
            if not -(1 << 62) <= seed < 1 << 62:
                counts["skipped"] += 1
                continue
            for grouped in (False, True):
                target = request(original, dict(case, seed=seed, group_elements=grouped))
                program = dict(case["program"], group_elements=grouped)
                actual = expected(request(native, dict(case, program=program)), False, False)
                diff = difference(target, actual)
                if diff or (grouped and difference(python, actual)):
                    raise RuntimeError((case, grouped, diff or difference(python, actual)))
                counts[origin, grouped] += 1
        for worker in (original, native):
            worker.stdin.close()
            if worker.wait():
                raise RuntimeError("failed worker")
    print(counts)


if __name__ == "__main__":
    main()
