"""Freeze one generated example at every tested budget boundary."""
import argparse
import json

from differential import ROOT, BUDGETS, oracle, ref

TARGET = ROOT.parent / "fixtures" / "oracle" / "budgets.json"


def corpus():
    data = ref.corpus(seeds=())
    data["schema"] = "oracle-values-1"
    report = json.loads((ROOT / "reports" / "budgets.json").read_text())
    families = set()
    for budget in BUDGETS:
        family, case = next(
            (batch["family"], case)
            for batch in report["batches"] if batch["family"] not in families
            for case in batch["inputs"] if case["budget"] == budget
        )
        families.add(family)
        run = oracle.record(case["program"], case["seed"], budget)
        data["runs"].append(dict(run, budget=budget))
    return ref.encode(data)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    encoded = json.dumps(corpus(), sort_keys=True, indent=2, allow_nan=False) + "\n"
    if args.check:
        if TARGET.read_text() != encoded:
            raise SystemExit("budget drift")
    else:
        TARGET.write_text(encoded)
