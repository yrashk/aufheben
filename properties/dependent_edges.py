"""Freeze four generated boundary cases and check their behavior independently."""
import argparse
import json

from differential import ROOT, oracle, ref

TARGET = ROOT.parent / "fixtures" / "oracle" / "dependent-edges.json"


def corpus():
    report = json.loads((ROOT / "reports" / "dependent-edges.json").read_text())
    cases = report["batches"][0]["inputs"]
    data = ref.corpus(seeds=())
    data["schema"] = "oracle-values-1"
    # Cross -2^53, sample above 2^62 with budget one, touch both i64 endpoints.
    for i in (17, 18, 32, 58):
        case = cases[i]
        run = oracle.record(case["program"], case["seed"], case["budget"])
        data["runs"].append(dict(run, budget=case["budget"]))
    return ref.encode(data)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    encoded = json.dumps(corpus(), sort_keys=True, indent=2, allow_nan=False) + "\n"
    if args.check:
        if TARGET.read_text() != encoded:
            raise SystemExit("dependent boundary drift")
    else:
        TARGET.write_text(encoded)
