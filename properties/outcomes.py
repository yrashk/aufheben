"""Freeze termination behavior and the sparse-predicate shrink regression."""
import argparse
import json

from differential import ROOT, oracle, ref

TARGET = ROOT.parent / "fixtures" / "oracle" / "outcomes.json"


def corpus():
    data = ref.corpus(seeds=())
    data["schema"] = "oracle-values-1"
    for suppressed in (False, True):
        for p in (dict(kind="filter", lo=0, hi=0, divisor=2),
                  dict(kind="integer", lo=1, hi=9, multiple_of=10)):
            run = oracle.record(dict(p, suppress_filter=suppressed), 42)
            assert len(run["trace"]) == (459 if suppressed else 50)
            assert run["result"]["status"] == ("unsatisfiable" if suppressed else "health_check")
            data["runs"].append(run)
    # Sparse assumptions can pass a few times before the health check fires.
    data["runs"].append(ref.record(dict(kind="integer", lo=-27, hi=93, multiple_of=22),
                                   5625365687872163665))
    data["runs"].append(ref.record(dict(kind="integer", lo=-50, hi=50, fail_at=2,
                                        fail_through=30), 42))
    prior = json.loads((ROOT / "reports" / "divisible-before.json").read_text())
    for finding in prior["batches"][0]["findings"]:
        for key in ("first", "reduced"):
            case = finding[key]
            data["runs"].append(ref.record(case["program"], case["seed"]))
    return ref.encode(data)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    encoded = json.dumps(corpus(), sort_keys=True, indent=2, allow_nan=False) + "\n"
    if args.check:
        if TARGET.read_text() != encoded:
            raise SystemExit("outcome drift")
    else:
        TARGET.write_text(encoded)
