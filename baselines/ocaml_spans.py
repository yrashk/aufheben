"""Hold list values fixed while varying the grouping of each OCaml element."""
import argparse
from collections import Counter
from contextlib import ExitStack
import json
from pathlib import Path
import subprocess

from run import ROOT, DEFAULT, command, decode, difference, expected, request, unsupported, version
import oracle


def programs():
    for path in sorted((ROOT / "fixtures").rglob("*.json")):
        corpus = json.loads(path.read_text())
        for run in corpus["runs"]:
            p = decode(run["program"])
            if p["kind"] != "list" or unsupported("ocaml", p):
                continue
            seed = decode(run["seed"])
            if not -(1 << 62) <= (seed+2**63) % 2**64 - 2**63 < 1 << 62:
                continue
            budget = run.get("budget", corpus["settings"]["test_cases"])
            yield "fixtures", dict(program=p, seed=seed, budget=budget), expected(run, False, False)
    if (oracle.h.__version__, oracle.h._native.version()) != ("0.6.1", "0.53.8"):
        raise RuntimeError("use the pinned oracle environment")
    source = json.loads((ROOT / "properties/reports/ocaml-span-sums.json").read_text())
    for case in source["batches"][0]["inputs"]:
        run = oracle.record(case["program"], case["seed"], case["budget"])
        yield "fresh", case, expected(run, False, False)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=DEFAULT)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    cache = args.cache.resolve()
    groups = dict(fixtures=Counter(), fresh=Counter())
    identities = {}
    with ExitStack() as stack:
        def open_worker(name):
            worker = stack.enter_context(subprocess.Popen(command(name, cache), cwd=cache,
                stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True))
            identity = json.loads(worker.stdout.readline())
            identities[name] = identity
            binding = {"ocaml": "0.28.3", "rust": "0.54.8"}[name]
            if identity["binding"] != binding or identity.get("core", version(name)) != "0.53.8":
                raise RuntimeError(identity)
            return worker

        rust = open_worker("rust")
        ocaml = open_worker("ocaml")

        def compare(case):
            target = request(rust, case)
            local = dict(case, seed=(case["seed"]+2**63) % 2**64 - 2**63)
            raw = request(ocaml, local)
            mapped = request(ocaml, dict(local, map_elements=True))
            grouped = request(ocaml, dict(local, group_elements=True))
            for result in (target, raw, mapped, grouped):
                if "error" in result:
                    raise RuntimeError((case, result))
            return target, raw, mapped, grouped

        witness = json.loads((ROOT / "baselines/reports/ocaml-vs-rust-reduced.json").read_text())["reduced"]
        target, raw, mapped, grouped = compare(witness)
        evidence = dict(case=witness, original=difference(target, raw),
                        mapped=difference(target, mapped), grouped=difference(target, grouped))
        for origin, case, python in programs():
            counts = groups[origin]
            if not -(1 << 62) <= (case["seed"]+2**63) % 2**64 - 2**63 < 1 << 62:
                counts["skipped_seed"] += 1
                continue
            target, raw, mapped, grouped = compare(case)
            counts["compared"] += 1
            if difference(python, target):
                raise RuntimeError(("original Rust vs pinned oracle", case))
            if difference(raw, mapped):
                counts["mapped_changes"] += 1
            counts["raw_matches"] += int(not difference(target, raw))
            counts["mapped_matches"] += int(not difference(target, mapped))
            counts["grouped_matches"] += int(not difference(target, grouped))
        for worker in (rust, ocaml):
            worker.stdin.close()
            if worker.wait():
                raise RuntimeError("failed worker")
    result = dict(core="0.53.8", identities=identities, witness=evidence, counts=groups)
    args.out.write_text(json.dumps(result, indent=2)+"\n")
    print(result)
    if not evidence["original"] or evidence["grouped"] or evidence["original"] != evidence["mapped"]:
        raise RuntimeError("unexpected control on the reduced witness")
    for counts in groups.values():
        if not counts["compared"] or counts["grouped_matches"] != counts["compared"] or counts["mapped_changes"]:
            raise RuntimeError("unexpected OCaml span behavior")


if __name__ == "__main__":
    main()
