"""Freeze a small, deterministic sample from each generated program family."""
import argparse
import json

from differential import ROOT, EXTENDED, ref

TARGET = ROOT.parent / "fixtures" / "composition.json"


def corpus():
    data = ref.corpus(seeds=())
    report = json.loads((ROOT / "reports" / "composition.json").read_text())
    for batch in report["batches"]:
        if batch["family"] not in EXTENDED:
            raise ValueError(batch["family"])
        for item in batch["inputs"][1:5]:
            data["runs"].append(ref.record(item["program"], item["seed"]))
    return ref.encode(data)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    encoded = json.dumps(corpus(), sort_keys=True, indent=2, allow_nan=False) + "\n"
    if args.check:
        if TARGET.read_text() != encoded:
            raise SystemExit("composition drift")
    else:
        TARGET.write_text(encoded)
