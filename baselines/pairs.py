"""Compare original OCaml and Rust integer list callbacks with pinned Python."""
import argparse
from collections import Counter
from contextlib import ExitStack
import json
from pathlib import Path
import subprocess

from run import DEFAULT, ROOT, command, difference, expected, request, version
from recheck import cases
import oracle


SUITES = {
    "vectors": ("clojure-vectors",),
    "fixed": ("ocaml-pairs", "ocaml-pairs-small", "fixed-pair-wide"),
    "variable": ("rust-multi", "rust-four"),
    "minimum": ("nonempty", "min-two-fresh"),
    "continuation": ("sum-continuation-before", "sum-continuation", "sum-continuation-ocaml"),
}


def run(cache, suite="fixed"):
    if (oracle.h.__version__, oracle.h._native.version()) != ("0.6.1", "0.53.8"):
        raise RuntimeError("use the pinned oracle environment")
    reports = SUITES[suite]
    grouped = suite != "fixed"
    summary = {}
    with ExitStack() as stack:
        workers = {}
        for name, binding in (("ocaml", "0.28.3"), ("rust", "0.54.8")):
            worker = stack.enter_context(subprocess.Popen(
                command(name, cache), cwd=cache, stdin=subprocess.PIPE,
                stdout=subprocess.PIPE, text=True))
            identity = json.loads(worker.stdout.readline())
            if identity["binding"] != binding or identity.get("core", version(name)) != "0.53.8":
                raise RuntimeError(identity)
            workers[name] = worker
            summary[name] = dict(identity=identity, core=version(name), counts=Counter(), differences=[])
        if grouped:
            summary["ocaml"]["element_generator"] = "grouped composite"
        for report in reports:
            source = json.loads((ROOT / "properties/reports" / (report + ".json")).read_text())
            for index, (_, case) in enumerate(cases(source, None)):
                p = case["program"]
                result = oracle.record(p, case["seed"], case["budget"])
                for name, worker in workers.items():
                    counts = summary[name]["counts"]
                    seed = case["seed"]
                    if name == "ocaml" and seed >= 2**63:
                        seed -= 2**64
                    fits = name != "ocaml" or -2**62 <= seed < 2**62
                    for replay in (False, True):
                        payload = dict(case, seed=seed if fits else 0)
                        if grouped and name == "ocaml":
                            payload["group_elements"] = True
                        if replay:
                            if result["result"]["status"] != "fail":
                                continue
                            payload["blob"] = result["result"]["blob"]
                            counts["replays"] += 1
                        elif not fits:
                            counts["outside_ocaml_seed"] += 1
                            continue
                        else:
                            counts["runs"] += 1
                        actual = request(worker, payload)
                        target = expected(result, False, replay)
                        if diff := difference(target, actual):
                            summary[name]["differences"].append(dict(
                                report=report, index=index, replay=replay, difference=diff))
                        else:
                            counts["matching_replays" if replay else "matching_runs"] += 1
        for worker in workers.values():
            worker.stdin.close()
            if worker.wait():
                raise RuntimeError("baseline worker failed")
    return summary


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=DEFAULT)
    parser.add_argument("--out", type=Path, required=True)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--vectors", dest="suite", action="store_const", const="vectors",
                       help="check fixed vector copy mutations and pair shrinking")
    group.add_argument("--continuation", dest="suite", action="store_const", const="continuation",
                       help="check the 16-choice continuation budget")
    group.add_argument("--minimum", dest="suite", action="store_const", const="minimum",
                       help="compare lists with one or two required elements")
    group.add_argument("--variable", dest="suite", action="store_const", const="variable",
                        help="compare multi-element sum campaigns with matching spans")
    parser.set_defaults(suite="fixed")
    args = parser.parse_args()
    summary = run(args.cache.resolve(), args.suite)
    args.out.write_text(json.dumps(summary, indent=2)+"\n")
    for name, data in summary.items():
        print(name, data["counts"], len(data["differences"]), "differences")
    raise SystemExit(int(any(data["differences"] for data in summary.values())))
