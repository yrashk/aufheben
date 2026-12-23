"""External oracle campaign. Compare exact scalar events and returned blob strings."""
import argparse
from collections import Counter
import json
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "properties"))
import scalar_replay as scalar


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=328826904109)
    parser.add_argument("--cases", type=int, default=32)
    parser.add_argument("--worker", nargs=argparse.REMAINDER, required=True)
    args = parser.parse_args()
    scalar.ref.corpus(seeds=())
    programs = scalar.programs(args.seed, args.cases)
    probes = [case for p, seed in programs for case in scalar.probes(p, seed)]
    # Only requests cross the worker boundary, even for negative controls.
    lines = "".join(json.dumps(req, allow_nan=False) + "\n" for _, req, _ in probes)
    result = subprocess.run(args.worker, text=True, input=lines, stdout=subprocess.PIPE,
                            check=True)
    counts = Counter()
    for (variant, req, expected), line in zip(probes, result.stdout.splitlines(), strict=True):
        actual = json.loads(line)
        if expected is None:
            diff = "error" not in actual
            counts["invalid"] += 1
        else:
            diff = scalar.replay_difference(expected, actual, exact_blob=True)
            counts["valid"] += 1
        if diff:
            counts["differences"] += 1
            print(json.dumps(dict(variant=variant, request=req, response=actual, diff=diff)))
    print(f"{len(probes)} probes, {counts['valid']} valid, {counts['invalid']} invalid, "
          f"{counts['differences']} differences")
    return int(bool(counts["differences"]) or not probes)


if __name__ == "__main__":
    raise SystemExit(main())
