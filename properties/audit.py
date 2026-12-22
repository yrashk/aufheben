"""Replay the historical campaigns against the current engine and pinned oracle."""
import argparse
from pathlib import Path
import json
from conformance import DEFAULT_WORKER
import subprocess
from differential import ROOT, Campaign, ORIGINAL, ref

REPORTS = ROOT / "reports"
NAMES = ("baseline", "validation", "holdout", "final-check", "independent", "unseen")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", type=Path)
    parser.add_argument("--family", choices=ORIGINAL, action="append")
    parser.add_argument("--worker", nargs=argparse.REMAINDER, default=DEFAULT_WORKER)
    args = parser.parse_args()
    if (args.family or args.worker != DEFAULT_WORKER) and not args.out:
        parser.error("use --out before --worker to keep the Racket audit separate")
    corpus = ref.corpus(seeds=())
    summaries = []
    original_seeds = set(ref.SEEDS + ref.EXTRA_SEEDS)
    previous = set(original_seeds)
    mismatches = 0
    programs = set()
    with subprocess.Popen(args.worker, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as worker:
        campaign = Campaign(worker)
        for name in NAMES:
            report = json.loads((REPORTS / (name + ".json")).read_text())
            batches = report["batches"]
            if report["control"] or tuple(b["family"] for b in batches) != ORIGINAL:
                raise ValueError("expected complete real campaign " + name)
            cases = [x for batch in batches for x in batch["inputs"]]
            if len(cases) != report["cases"] * len(ORIGINAL):
                raise ValueError("incomplete inputs")
            if args.family:
                batches = [b for b in batches if b["family"] in args.family]
                cases = [x for b in batches for x in b["inputs"]]
            seeds = {x["seed"] for x in cases}
            findings = [f for b in batches for f in b["findings"]]
            witnesses = [f["reduced"] for f in findings]
            programs.update(json.dumps(x["program"], sort_keys=True) for x in cases)
            errors = []
            for case in cases + witnesses:
                diff = campaign.check(case)
                if diff:
                    errors.append(dict(case=case, difference=diff))
            for case in witnesses:
                corpus["runs"].append(ref.record(case["program"], case["seed"]))
            mismatches += len(errors)
            summary = dict(name=name, generated=len(cases), unique_seeds=len(seeds),
                           seed_overlap=len(seeds & previous), historical_mismatches=sum(
                               b["failures"] for b in batches), reduced=len(witnesses),
                           remaining=errors)
            previous.update(seeds)
            summaries.append(summary)
            print(name, len(cases), "inputs,", len(witnesses), "witnesses,", len(errors),
                  "remaining mismatches", flush=True)
    result = dict(reports=summaries, distinct_programs=len(programs),
                  fresh_seeds=len(previous - original_seeds), unique_comparisons=len(campaign.cache))
    if args.family:
        result["families"] = args.family
    (args.out or REPORTS / "audit.json").write_text(json.dumps(result, indent=2) + "\n")
    if mismatches:
        raise SystemExit(1)
    if args.out:
        return
    (ROOT.parent / "fixtures" / "regressions.json").write_text(
        json.dumps(ref.encode(corpus), sort_keys=True, indent=2) + "\n")


if __name__ == "__main__":
    main()
