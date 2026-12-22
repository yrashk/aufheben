"""Freeze clone runs without changing the shared core corpus."""
import argparse
import json
from pathlib import Path

import oracle
import reference as ref
from recheck import cases

ROOT = Path(__file__).resolve().parent


def inputs():
    before = json.loads((ROOT / "reports/clone-before.json").read_text())
    for origin, case in cases(before, None):
        if origin == "reduced":
            yield case
    for seed in (0, 1, 2**64-1):
        for steps in (
            [["clone", 0], ["clone", 0], ["int", 0], ["int", 2], ["int", 1]],
            [["clone", 0], ["boolean", 1], ["clone", 1], ["int", 2], ["int", 1]],
        ):
            yield dict(program=dict(kind="streams", lo=0, hi=10, steps=steps, fail_at=0),
                       seed=seed, budget=1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    corpus = ref.corpus(seeds=())
    corpus["schema"] = "oracle-values-1"
    corpus["settings"]["phases"] = ["generate"]
    for case in inputs():
        run = oracle.record(case["program"], case["seed"], case["budget"])
        corpus["runs"].append(dict(run, budget=case["budget"]))
    text = json.dumps(ref.encode(corpus), indent=2, sort_keys=True) + "\n"
    path = ROOT / "fixtures/clone-streams.json"
    save(path, text, args.check)
    corpus = ref.corpus(seeds=())
    corpus["schema"] = "oracle-values-1"
    for depth in (1, 2):
        steps = [["clone", i] for i in range(depth)] + [["int", depth]]
        p = dict(kind="streams", steps=steps, lo=0, hi=100, fail_at=4, shrink=True)
        corpus["runs"].append(dict(oracle.record(p, 1, 20), budget=20))
    for order in ((1, 2), (2, 1)):
        steps = [["clone", 0], ["clone", 0]] + [["int", i] for i in order]
        p = dict(kind="streams", steps=steps, lo=0, hi=100, fail_at=4, shrink=True)
        corpus["runs"].append(dict(oracle.record(p, 1, 1), budget=1))
    for seed, budget, hi, threshold in [(1, 1, 10, 4), (1787, 12, 11, 11)]:
        steps = [["clone", 0], ["int", 1], ["int", 1]]
        p = dict(kind="streams", steps=steps, lo=0, hi=hi, fail_at=threshold, shrink=True)
        corpus["runs"].append(dict(oracle.record(p, seed, budget), budget=budget))
    for seed, predicate in [(68, dict(fail_at=-6, fail_through=-4)), (3, dict(fail_at=4))]:
        steps = [["clone", 0], ["int", 1], ["int", 1]]
        p = dict(kind="streams", steps=steps, lo=-3, hi=3, shrink=True, **predicate)
        corpus["runs"].append(dict(oracle.record(p, seed, 1), budget=1))
    for seed, midpoint in [(5, 2**63), (0, -(2**63))]:
        predicate = (dict(fail_at=2*midpoint) if midpoint > 0 else
                     dict(fail_at=2*midpoint-2, fail_through=2*midpoint))
        p = dict(kind="streams", steps=[["clone", 0], ["int", 1], ["int", 1]],
                 lo=midpoint-1, hi=midpoint+1, shrink=True, **predicate)
        corpus["runs"].append(dict(oracle.record(p, seed, 1), budget=1))
    for a, b, seed, threshold in [(10, 1, 11, 1), (3, 10, 1, 7), (10, 3, 1, 7)]:
        p = dict(kind="streams", steps=[["clone", 0], ["int", 1], ["int", 1, 0, b]],
                 lo=0, hi=a, shrink=True, fail_at=threshold)
        corpus["runs"].append(dict(oracle.record(p, seed, 1), budget=1))
    for seed in (2, 7):
        p = dict(kind="streams", steps=[["clone", 0], ["clone", 0],
                                        ["int", 1, 0, 2], ["int", 2, 5, 9]],
                 lo=0, hi=1, shrink=True, fail_at=0)
        corpus["runs"].append(dict(oracle.record(p, seed, 1), budget=1))
    save(ROOT / "fixtures/clone-shrink.json",
         json.dumps(ref.encode(corpus), sort_keys=True, indent=2) + "\n", args.check)


def save(path, text, check):
    if check:
        if path.read_text() != text:
            raise SystemExit(f"{path.name} changed")
    else:
        path.write_text(text)


if __name__ == "__main__":
    main()
