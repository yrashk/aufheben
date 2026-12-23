"""Exercise recursive draws and independent replay of unshrunk failures."""
import argparse
import base64
from contextlib import ExitStack
import hashlib
import json
from pathlib import Path
import shlex
import subprocess

from conformance import difference, request
from mixed_campaign import check, check_envelopes, payload, prefix_payload, reference
from oracle import validate_tree
from recheck import cases, h, ref


def probes(report):
    if (report["hegeltest"], report["libhegel"]) != (h.__version__, h._native.version()):
        raise ValueError("different reference engine")
    for _, case in cases(report, None):
        p = case["program"]
        if p["kind"] != "tree":
            raise ValueError("expected a tree program")
        # Generate one random draw, irrespective of the original campaign budget.
        item = dict(program=p, seed=case["seed"])
        event, blob = reference(item)
        validate_tree(p, dict(event, verdict="pass"), fresh=True, encoded=True)
        replayed, _ = reference(item, blob)
        if difference(event["draws"], replayed["draws"]):
            raise ValueError(("reference replay", case))
        yield dict(item, event=event, blob=blob)


def verify(worker, item):
    case = dict(program=item["program"], seed=item["seed"])
    check(worker, ref.encode(case), item["event"], item["blob"], case)
    check_envelopes(worker, ref.encode(item))
    # An ordinary finish marker is required. A forced third stop is
    # reconstructed by the engine even if the recorded tape ends early.
    n = len(item["event"]["choice_nodes"])
    truncated = prefix_payload(payload(item["blob"]), n - 1)
    blob = base64.b64encode(bytes([0]) + truncated).decode()
    response = request(worker, dict(op="replay", program=ref.encode(item["program"]), blob=blob))
    if item["event"]["choice_nodes"][-1]["was_forced"]:
        if difference(item["event"], response.get("event")) or payload(response["blob"]) != payload(item["blob"]):
            raise ValueError(("missing forced stop", case, response))
    elif not response.get("error"):
        raise ValueError(("missing finish marker", case, response))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("--worker", action="append", required=True)
    parser.add_argument("--record", type=Path, help="write a report only after every worker passes")
    parser.add_argument("--ids", nargs="+", help="worker IDs in the same order as --worker")
    args = parser.parse_args()
    if args.record:
        if args.record.resolve() == args.report.resolve():
            parser.error("refusing to overwrite replay inputs")
        if not args.ids or len(args.ids) != len(args.worker) or len(set(args.ids)) != len(args.worker):
            parser.error("recording requires one distinct ID per worker")
        revision = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
    elif args.ids:
        parser.error("--ids requires --record")
    raw = args.report.read_bytes()
    total = forced = 0
    with ExitStack() as stack:
        workers = [stack.enter_context(subprocess.Popen(shlex.split(cmd), stdin=subprocess.PIPE,
                                                        stdout=subprocess.PIPE, text=True))
                   for cmd in args.worker]
        for item in probes(json.loads(raw)):
            for worker in workers:
                try:
                    verify(worker, item)
                except ValueError as e:
                    raise ValueError(worker.args, str(e)) from e
            total += 1
            forced += int(item["event"]["choice_nodes"][-1]["was_forced"])
        for worker in workers:
            worker.stdin.close()
            if worker.wait():
                raise RuntimeError(worker.args)
    if not total:
        parser.error("no cases")
    if args.record:
        report = dict(revision=revision, hegeltest=h.__version__, libhegel=h._native.version(),
                      source=args.report.name, sha256=hashlib.sha256(raw).hexdigest(),
                      programs=total, forced_stops=forced, workers={name: total for name in args.ids})
        args.record.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    print(total, "tree programs per worker,", len(workers), "workers")


if __name__ == "__main__":
    main()
