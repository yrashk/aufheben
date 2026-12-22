"""Freeze five generated unsigned cases and check their behavior independently."""
import argparse
import json

from differential import ROOT, oracle, ref

TARGET = ROOT.parent / "fixtures" / "oracle" / "unsigned64.json"


def corpus():
    report = json.loads((ROOT / "reports" / "unsigned64.json").read_text())
    cases = report["batches"][0]["inputs"]
    data = ref.corpus(seeds=())
    data["schema"] = "oracle-values-1"
    # Cover 10^19, the final pair, MaxUint64 alone, the sign bit and the whole domain.
    for i in (3, 4, 5, 8, 44):
        case = cases[i]
        run = oracle.record(case["program"], case["seed"], case["budget"])
        p = case["program"]
        for event in run["trace"]:
            x, = event["draws"]
            node, = event["choice_nodes"]
            if type(x) is not int or not 0 <= p["lo"] <= x <= p["hi"] < 2**64:
                raise ValueError("bad unsigned draw")
            if ref.encode(node["value"]) != ref.encode(x):
                raise ValueError("integer precision loss")
        data["runs"].append(dict(run, budget=case["budget"]))
    return ref.encode(data)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    encoded = json.dumps(corpus(), sort_keys=True, indent=2, allow_nan=False) + "\n"
    if args.check:
        if TARGET.read_text() != encoded:
            raise SystemExit("unsigned boundary drift")
    else:
        TARGET.write_text(encoded)
