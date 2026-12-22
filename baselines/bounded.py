"""Compare bounded integer builders and the coarse probe on original engines."""
import argparse
import json
from pathlib import Path

from int32 import DEFAULT, ROOT, cases, check, oracle


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=DEFAULT)
    cache = parser.parse_args().cache.resolve()
    if (oracle.h.__version__, oracle.h._native.version()) != ("0.6.1", "0.53.8"):
        raise RuntimeError("use the pinned Python oracle")
    report = json.loads((ROOT / "properties/reports/bounded-integral-before.json").read_text())
    inputs = [case for _, case in cases(report, ["bounded-integral"])]
    if len(inputs) != 193:
        raise RuntimeError("expected 192 cases and one reduction")
    runs = [(x, oracle.record(x["program"], x["seed"], x["budget"])) for x in inputs]
    probe = dict(program=dict(kind="integer", lo=0, hi=2, fail_at=0, fail_through=1),
                 seed=1, budget=1)
    run = oracle.record(probe["program"], 1, 1)
    result = {"probe": probe}
    for name in ("rust", "haskell"):
        entry = check(name, cache, runs)
        rows = []
        check(name, cache, [(probe, run)], lambda *args: rows.append(args))
        entry["probe_draws"] = {mode: [event["draws"] for event in actual["trace"]]
                                for mode, actual, _ in rows}
        result[name] = entry
    print(json.dumps(result, sort_keys=True, indent=2))


if __name__ == "__main__":
    main()
