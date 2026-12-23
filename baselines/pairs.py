"""Compare original Rust and OCaml callbacks with pinned Python."""
import argparse
from collections import Counter
from contextlib import ExitStack
import hashlib
import json
from pathlib import Path
import subprocess

from run import DEFAULT, PINS, ROOT, command, decode, difference, expected, fits_stream, request, version
from recheck import cases
import oracle
import reference as ref
from reference import encode


SUITES = {
    "counted": ("counted-replay", "counted-replay-shrunk", "counted-filter", "count-filter-fresh",
                "lean-count-filter-before", "odin-count-filter-before", "swift-count-filter-before",
                "counted-zero-before", "counted-zero-frontend-before", "counted-zero-cache-before",
                "counted-zero-range", "counted-zero-random", "counted-zero-fresh",
                "counted-one-before", "counted-one", "counted-one-single",
                "counted-two-before", "counted-two-cache-before", "counted-two-fresh", "counted-two-single",
                "filtered-minimum-before", "counted-filter-window-before",
                "counted-filter-window", "counted-filter-window-single",
                "counted-three-before", "counted-three", "counted-three-single",
                "counted-three-starts",
                "counted-three-wide-before", "counted-three-wide", "counted-three-wide-single",
                "counted-bound-shift", "counted-long-before", "counted-long", "counted-long-single",
                "counted-six-before", "counted-six", "counted-six-single",
                "counted-upper-before", "counted-upper", "counted-upper-single"),
    "stream_cross": ("java-streams", "typescript-clones", "rust-clone-fresh",
                     "rust-clone-before", "swift-clones", "ocaml-clones",
                     "clojure-clones", "rust-clones"),
    "streams": (
        "clone-before", "clone-streams", "clone-shrink", "clone-window",
        "clone-siblings", "clone-sibling-window", "clone-sibling-bounds-before",
        "clone-sibling-ranges", "clone-pair-wide",
        "clone-pair-before", "clone-pairs", "clone-pair-offsets", "clone-pair-signed",
        "clone-pair-window", "clone-limits-before", "clone-limits",
        "clone-pair-primitive",
    ),
    "vectors": ("clojure-vectors",),
    "fixed": ("ocaml-pairs", "ocaml-pairs-small", "fixed-pair-wide"),
    "variable": ("rust-multi", "rust-four"),
    "minimum": ("nonempty", "min-two-fresh"),
    "continuation": ("sum-continuation-before", "sum-continuation", "sum-continuation-ocaml"),
}


def inputs(source):
    if "examples" in source:
        for example in source["examples"]:
            yield example["case"]
    elif "batches" in source:
        for _, case in cases(source, None):
            yield dict(case, budget=case.get("budget", ref.OPTIONS["test_cases"]))
    else:
        for run in source["runs"]:
            yield dict(program=run["program"], seed=run["seed"], budget=source["budget"])


def run(cache, suite="fixed"):
    if (oracle.h.__version__, oracle.h._native.version()) != ("0.6.1", "0.53.8"):
        raise RuntimeError("use the pinned oracle environment")
    reports = SUITES[suite]
    streams = suite in ("streams", "stream_cross")
    rust_only = streams or suite == "counted"
    grouped = suite != "fixed" and not rust_only
    summary = {}
    with ExitStack() as stack:
        workers = {}
        for name, binding in (("ocaml", "0.28.3"), ("rust", "0.54.8")):
            if rust_only and name == "ocaml":
                continue
            worker = stack.enter_context(subprocess.Popen(
                command(name, cache), cwd=cache, stdin=subprocess.PIPE,
                stdout=subprocess.PIPE, text=True))
            identity = json.loads(worker.stdout.readline())
            if identity["binding"] != binding or identity.get("core", version(name)) != "0.53.8":
                raise RuntimeError(identity)
            workers[name] = worker
            summary[name] = dict(identity=identity, core=version(name), counts=Counter(), differences=[])
        if rust_only:
            summary["rust"].update(reports=reports, revision=PINS["rust"], oracle="hegeltest 0.6.1")
            digest = hashlib.sha256()
        if grouped:
            summary["ocaml"]["element_generator"] = "grouped composite"
        for report in reports:
            data = (ROOT / "properties/reports" / (report + ".json")).read_bytes()
            if rust_only:
                digest.update(data)
            source = json.loads(data)
            if suite == "counted":
                before = summary["rust"]["counts"].copy()
            for index, case in enumerate(inputs(source)):
                p = case["program"]
                if streams and not fits_stream(p):
                    summary["rust"]["counts"]["outside_generator_range"] += 1
                    continue
                if suite == "counted" and "runs" in source:
                    phases = ref.PHASES if source["shrink"] else (ref.h.Phase.generate,)
                    result = ref.record(p, case["seed"], budget=case["budget"], phases=phases)
                    frozen = source["runs"][index]
                    if any(result["result"][k] != frozen[k] for k in ("blob", "draws")):
                        raise ValueError(("oracle drift", report, index))
                    case = dict(case, program=dict(p, shrink=source["shrink"]))
                else:
                    result = oracle.record(p, case["seed"], case["budget"])
                    if "examples" in source:
                        frozen = source["examples"][index]["reference"]
                        if (result["result"] != frozen["result"] or len(result["trace"]) != frozen["callbacks"]
                                or result["trace"][-1]["verdict"] != frozen["last"]):
                            raise ValueError(("oracle drift", report, index))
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
                        if rust_only and not replay:
                            counts["callbacks"] += len(result["trace"])
                        if streams:
                            payload["program"] = encode(p)
                        actual = request(worker, payload)
                        if streams:
                            actual = decode(actual)
                        target = expected(result, False, replay)
                        if diff := difference(target, actual):
                            summary[name]["differences"].append(dict(
                                report=report, index=index, replay=replay, difference=diff))
                        else:
                            counts["matching_replays" if replay else "matching_runs"] += 1
            if suite == "counted":
                rust = summary["rust"]
                rust.setdefault("per_report", {})[report] = rust["counts"] - before
        if rust_only:
            summary["rust"]["corpus_sha256"] = digest.hexdigest()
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
    group.add_argument("--counted", dest="suite", action="store_const", const="counted",
                       help="compare counted filters, generation, shrinking and replay in Rust")
    group.add_argument("--stream-cross", dest="suite", action="store_const", const="stream_cross",
                       help="check the original Rust API on newer native clone campaigns")
    group.add_argument("--streams", dest="suite", action="store_const", const="streams",
                       help="compare Rust TestCase clones with Python including replay")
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
