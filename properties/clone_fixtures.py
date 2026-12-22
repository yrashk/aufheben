"""Freeze generation-only clone runs without changing the shared core corpus."""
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
    if args.check:
        if path.read_text() != text:
            raise SystemExit("clone fixtures changed")
    else:
        path.write_text(text)


if __name__ == "__main__":
    main()
