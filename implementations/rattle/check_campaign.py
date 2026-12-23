"""Run a fresh catalog sample and replay every oracle failure in a second process."""
import argparse
import json
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "properties"))
from conformance import compare, difference
from matrix import examples, h


def run(worker, requests):
    data = "".join(json.dumps(x, allow_nan=False) + "\n" for x in requests)
    result = subprocess.run([worker], input=data, text=True, stdout=subprocess.PIPE)
    if result.returncode:
        raise RuntimeError(f"worker exited with status {result.returncode}")
    # U+0085 and U+2028 are legal inside a JSON string.
    lines = result.stdout.removesuffix("\n").split("\n") if result.stdout else []
    return [json.loads(line) for line in lines]


def check(worker, seed, count):
    if (h.__version__, h._native.version()) != ("0.6.1", "0.53.8"):
        raise RuntimeError("unexpected oracle version")
    cases = list(examples(seed, count))
    if not cases:
        raise RuntimeError("empty catalog")
    rows = {}
    failures = []
    replays = []
    requests = [case for _, case, _ in cases]
    for (family, case, expected), actual in zip(cases, run(worker, requests), strict=True):
        row = rows.setdefault(family, dict(matched=0, replayed=0))
        mismatch = compare(expected, actual)
        if mismatch:
            failures.append(dict(family=family, case=case, difference=mismatch))
        else:
            row["matched"] += 1
        if "blob" in expected["result"]:
            blob = expected["result"]["blob"]
            request = dict(op="replay", program=case["program"], blob=blob)
            replays.append((family, request, dict(event=expected["trace"][-1], blob=blob)))
    replies = run(worker, [request for _, request, _ in replays])
    for (family, request, expected), actual in zip(replays, replies, strict=True):
        mismatch = difference(expected, actual)
        if mismatch:
            failures.append(dict(family=family, case=request, difference=mismatch))
        else:
            rows[family]["replayed"] += 1
    return dict(seed=seed, count=count, hegeltest=h.__version__, libhegel=h._native.version(),
                families=rows, failures=failures)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--worker", required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--seed", type=int, required=True)
    parser.add_argument("--count", type=int, default=12)
    args = parser.parse_args()
    if args.count < 1 or not 0 <= args.seed < 2**64:
        parser.error("expected a positive count and unsigned 64-bit seed")
    report = check(args.worker, args.seed, args.count)
    args.out.write_text(json.dumps(report, indent=2) + "\n")
    rows = report["families"]
    print(len(rows), "families,", sum(x["matched"] for x in rows.values()), "matches,",
          sum(x["replayed"] for x in rows.values()), "replays,", len(report["failures"]), "differences")
    sys.exit(int(bool(report["failures"])))
