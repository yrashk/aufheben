"""Compare unmodified upstream callbacks on the native matrix inputs."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import subprocess

from run import (DEFAULT, PINS, ROOT, command, decode, difference, expected,
                 request, unsupported, read_identity, final_replay, BASIC)
import oracle


def sample_skip(name, p):
    if p["kind"] not in BASIC:
        return p["kind"]
    reason = unsupported(name, p)
    if reason:
        return reason
    # The adapter computes the verdict using a fixed-width accumulator.
    # Check every possible prefix before sending the case to the worker.
    if p["kind"] == "list" and name in {
        "rust", "cpp", "go", "ocaml", "haskell", "odin", "semantical", "nassersala", "clojure"
    }:
        limit = 1 << (62 if name == "ocaml" else 63)
        if not -limit <= p["maximum"] * p["lo"] <= p["maximum"] * p["hi"] < limit:
            return "outside_adapter_sum"
    return None


def compare(name, worker, inputs):
    identity = read_identity(name, worker)
    rows = {}
    for i, raw in enumerate(inputs):
        family = raw["family"]
        row = rows.setdefault(family, dict(counts=Counter()))
        counts = row["counts"]
        p = decode(raw["program"])
        reason = sample_skip(name, p)
        seed = decode(raw["seed"])
        if name == "ocaml":
            if seed >= 1 << 63:
                seed -= 1 << 64
            if not -(1 << 62) <= seed < 1 << 62:
                reason = reason or "outside_ocaml_seed"
        if reason:
            counts["skipped"] += 1
            row.setdefault("skip", reason)
            continue
        case = dict(program=p, seed=seed, budget=raw["budget"])
        run = oracle.record(p, decode(raw["seed"]), case["budget"])
        for mode in ("run", "replay"):
            replay = mode == "replay"
            if replay and run["result"]["status"] != "fail":
                continue
            payload = dict(case, blob=run["result"]["blob"]) if replay else case
            actual = request(worker, payload)
            if name == "python" and "error" not in actual:
                actual = expected(actual, False, False)
            counts[mode] += 1
            if not replay:
                seeded = actual
            elif actual == seeded and "error" not in actual:
                counts["replay_equals_search"] += 1
            target_trace = expected(run, False, replay)
            diff = difference(target_trace, actual)
            if final_replay(name, mode, target_trace, actual):
                counts[mode + "_extra_confirmation"] += 1
            if "error" in actual:
                counts[mode + "_errors"] += 1
                row.setdefault(mode + "_error", dict(index=i, message=actual["error"]))
            elif diff is None:
                counts[mode + "_matches"] += 1
            else:
                field, target, observed = diff
                row.setdefault(mode + "_difference", dict(index=i, field=field,
                                                          oracle=target, actual=observed))
    return dict(project=name, revision=PINS[name], identity=identity, families=rows,
                inputs_sha256=hashlib.sha256(json.dumps(inputs, sort_keys=True).encode()).hexdigest())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("project", choices=sorted(PINS))
    parser.add_argument("--cache", type=Path, default=DEFAULT)
    parser.add_argument("--matrix", type=Path, default=ROOT/"properties/reports/matrix.json")
    parser.add_argument("--campaign", type=Path, help="Use generated inputs from a differential report")
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    matrix = json.loads(args.matrix.read_text())
    if (oracle.h.__version__, oracle.h._native.version()) != (matrix["hegeltest"], matrix["libhegel"]):
        raise ValueError("Oracle versions differ from matrix")
    inputs = matrix["inputs"]
    if args.campaign:
        batches = json.loads(args.campaign.read_text())["batches"]
        inputs = [dict(case, family=batch["family"]) for batch in batches for case in batch["inputs"]]
    cache = args.cache.resolve()
    with subprocess.Popen(command(args.project, cache), cwd=cache, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as worker:
        result = compare(args.project, worker, inputs)
        worker.stdin.close()
        if worker.wait(timeout=30):
            raise RuntimeError(args.project)
    print(sum((row["counts"] for row in result["families"].values()), Counter()))
    args.out.write_text(json.dumps(result, sort_keys=True, indent=2, allow_nan=False) + "\n")


if __name__ == "__main__":
    main()
