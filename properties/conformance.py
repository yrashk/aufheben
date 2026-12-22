"""Reference-free worker protocol and comparison. Standard library only."""
import argparse
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_WORKER = ["racket", str(ROOT / "implementations" / "racket" / "worker.rkt")]


def request(worker, case):
    print(json.dumps(case, allow_nan=False), file=worker.stdin, flush=True)
    line = worker.stdout.readline()
    if not line:
        raise RuntimeError(f"worker closed stdout on {case!r}")
    return json.loads(line)


def difference(a, b, path=""):
    if type(a) is not type(b):
        return path, a, b
    if isinstance(a, dict):
        for k in sorted(set(a) | set(b)):
            if k not in a or k not in b:
                return path + "." + k, a.get(k, "missing"), b.get(k, "missing")
            d = difference(a[k], b[k], path + "." + k)
            if d:
                return d
    elif isinstance(a, list):
        for i, (x, y) in enumerate(zip(a, b)):
            d = difference(x, y, f"{path}[{i}]")
            if d:
                return d
        if len(a) != len(b):
            return path + ".length", len(a), len(b)
    elif isinstance(a, float) and a.hex() != b.hex():
        return path, a, b
    elif a != b:
        return path, a, b


def compare(expected, actual):
    if "error" in actual:
        return dict(category="worker", error=actual["error"])
    for i, (x, y) in enumerate(zip(expected["trace"], actual["trace"])):
        diff = difference(x, y)
        if diff:
            key, rust, candidate = diff
            return dict(category=x["phase"] + ":" + key.split("[")[0], call=i, field=key,
                        rust=rust, candidate=candidate, rust_draws=x["draws"], candidate_draws=y.get("draws"))
    if len(expected["trace"]) != len(actual["trace"]):
        # A premature health check can shrink into an unrelated missing
        # shrink phase if both are classified only by callback count.
        category = "length"
        for side, run in (("rust", expected), ("candidate", actual)):
            if run["result"].get("status") == "health_check":
                category += f":{side}:{run['result'].get('check')}"
        return dict(category=category, rust=len(expected["trace"]), candidate=len(actual["trace"]))
    diff = difference(expected["result"], actual["result"])
    if diff:
        key, rust, candidate = diff
        return dict(category="result" + key, rust=rust, candidate=candidate)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--worker", nargs=argparse.REMAINDER, default=DEFAULT_WORKER)
    args = parser.parse_args()
    count = 0
    with subprocess.Popen(args.worker, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          text=True, encoding="utf-8") as worker:
        for path in sorted((ROOT / "fixtures").rglob("*.json")):
            corpus = json.loads(path.read_text())
            if corpus["schema"] not in (2, "oracle-values-1") or not corpus["runs"]:
                raise ValueError(f"unsupported or empty corpus {path}")
            for index, run in enumerate(corpus["runs"]):
                case = dict(program=run["program"], seed=run["seed"],
                            budget=run.get("budget", corpus["settings"]["test_cases"]))
                actual = request(worker, case)
                diff = compare(run, actual)
                if diff:
                    raise SystemExit(f"{path.name} run {index}: {case!r} {diff!r}")
                count += 1
    if not count or worker.returncode:
        raise SystemExit("no fixtures or worker failed")
    print(f"Matched {count} frozen runs")


if __name__ == "__main__":
    main()
